package main

import (
	"context"
	"embed"
	"errors"
	"fmt"
	"html/template"
	"log"
	"net/http"
	"net/url"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed templates/*.html
var templateFS embed.FS

//go:embed db/04_relatorios.sql
var relatoriosSQL string

var (
	db   *pgxpool.Pool
	tmpl *template.Template
)

func main() {
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		dsn = "postgres:///biblioteca?host=/tmp&sslmode=disable"
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		log.Fatal(err)
	}
	// Protocolo simples: os parâmetros são enviados como literais e o
	// PostgreSQL converte para o tipo da coluna; resultados vêm em texto.
	cfg.ConnConfig.DefaultQueryExecMode = pgx.QueryExecModeSimpleProtocol

	ctx := context.Background()
	for i := 0; ; i++ { // espera o banco subir (útil no docker compose)
		db, err = pgxpool.NewWithConfig(ctx, cfg)
		if err == nil {
			if err = db.Ping(ctx); err == nil {
				break
			}
		}
		if i >= 30 {
			log.Fatal("não foi possível conectar ao banco: ", err)
		}
		log.Println("aguardando o banco...", err)
		time.Sleep(time.Second)
	}

	tmpl = template.Must(template.New("").Funcs(template.FuncMap{
		"isNull": func(v *string) bool { return v == nil },
		"deref": func(v *string) string {
			if v == nil {
				return ""
			}
			return *v
		},
		"badge": badgeClass,
	}).ParseFS(templateFS, "templates/*.html"))

	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", handleHome)
	mux.HandleFunc("GET /t/{table}", handleList)
	mux.HandleFunc("GET /t/{table}/novo", handleNewForm)
	mux.HandleFunc("POST /t/{table}/novo", handleInsert)
	mux.HandleFunc("GET /t/{table}/editar", handleEditForm)
	mux.HandleFunc("POST /t/{table}/editar", handleUpdate)
	mux.HandleFunc("POST /t/{table}/excluir", handleDelete)
	mux.HandleFunc("GET /relatorios", handleReports)
	mux.HandleFunc("GET /capa/{isbn}", handleCapa)
	mux.Handle("GET /static/", http.FileServer(http.Dir(".")))

	addr := os.Getenv("ADDR")
	if addr == "" {
		addr = ":8080"
	}
	log.Printf("Biblioteca rodando em http://localhost%s", addr)
	log.Fatal(http.ListenAndServe(addr, mux))
}

// ---------------------------------------------------------------------
// Mensagem da última operação (mostrada uma vez na listagem)
// ---------------------------------------------------------------------

type Flash struct {
	OK  bool
	Msg string
	SQL string
}

var (
	flashMu sync.Mutex
	flashes = map[string]*Flash{}
)

func setFlash(table string, f *Flash) {
	flashMu.Lock()
	defer flashMu.Unlock()
	flashes[table] = f
}

func popFlash(table string) *Flash {
	flashMu.Lock()
	defer flashMu.Unlock()
	f := flashes[table]
	delete(flashes, table)
	return f
}

// ---------------------------------------------------------------------
// Consultas genéricas
// ---------------------------------------------------------------------

type Result struct {
	Cols []string
	Rows [][]*string // nil = NULL
}

func runQuery(ctx context.Context, sql string, args ...any) (*Result, error) {
	rows, err := db.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	res := &Result{}
	// no protocolo simples o erro só aparece após o primeiro Next()
	has := rows.Next()
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for _, fd := range rows.FieldDescriptions() {
		res.Cols = append(res.Cols, fd.Name)
	}
	for ; has; has = rows.Next() {
		raw := rows.RawValues()
		row := make([]*string, len(raw))
		for i, b := range raw {
			if b != nil {
				s := string(b)
				row[i] = &s
			}
		}
		res.Rows = append(res.Rows, row)
	}
	return res, rows.Err()
}

// showSQL devolve o comando com os parâmetros substituídos, só para exibição.
func showSQL(sql string, args []any) string {
	for i := len(args); i >= 1; i-- {
		var lit string
		switch v := args[i-1].(type) {
		case nil:
			lit = "NULL"
		case string:
			lit = "'" + strings.ReplaceAll(v, "'", "''") + "'"
		default:
			lit = fmt.Sprint(v)
		}
		sql = strings.ReplaceAll(sql, fmt.Sprintf("$%d", i), lit)
	}
	return sql
}

// dbError transforma o erro do PostgreSQL em uma mensagem legível.
func dbError(err error) string {
	var pe *pgconn.PgError
	if !errors.As(err, &pe) {
		return err.Error()
	}
	kind := map[string]string{
		"23505": "Violação de UNIQUE",
		"23503": "Violação de chave estrangeira",
		"23514": "Violação de CHECK",
		"23502": "Campo obrigatório (NOT NULL)",
		"22P02": "Valor inválido",
		"22007": "Data/hora inválida",
		"22008": "Data/hora fora do intervalo",
		"P0001": "Regra de negócio (trigger)",
	}[pe.Code]
	if kind == "" {
		kind = "Erro do banco " + pe.Code
	}
	msg := kind
	if pe.ConstraintName != "" {
		msg += " [" + pe.ConstraintName + "]"
	}
	msg += ": " + pe.Message
	if pe.Detail != "" {
		msg += " — " + pe.Detail
	}
	return msg
}

// ---------------------------------------------------------------------
// Páginas
// ---------------------------------------------------------------------

type Report struct {
	Title, Desc, SQL string
	Result           *Result
	Err              string
}

func parseReports() []Report {
	var out []Report
	parts := strings.Split(relatoriosSQL, "-- @titulo:")
	for _, p := range parts[1:] {
		lines := strings.Split(p, "\n")
		r := Report{Title: strings.TrimSpace(lines[0])}
		var body []string
		for _, l := range lines[1:] {
			if strings.HasPrefix(l, "-- @descricao:") {
				r.Desc = strings.TrimSpace(strings.TrimPrefix(l, "-- @descricao:"))
				continue
			}
			body = append(body, l)
		}
		r.SQL = strings.TrimSpace(strings.Join(body, "\n"))
		out = append(out, r)
	}
	return out
}

func render(w http.ResponseWriter, name string, data map[string]any) {
	data["Tables"] = tables
	if err := tmpl.ExecuteTemplate(w, name, data); err != nil {
		log.Println("template:", err)
	}
}

// Estatísticas do topo da página inicial
const statsSQL = `SELECT (SELECT COUNT(*) FROM livro)                                   AS livros,
       (SELECT COUNT(*) FROM exemplar)                                AS exemplares,
       (SELECT COUNT(*) FROM usuario)                                 AS usuarios,
       (SELECT COUNT(*) FROM emprestimo WHERE data_devolucao IS NULL) AS em_aberto,
       (SELECT COUNT(*) FROM emprestimo
         WHERE data_devolucao IS NULL AND data_prevista < CURRENT_DATE) AS atrasados`

// Acervo: um card por livro, com autores e exemplares disponíveis
const acervoSQL = `SELECT l.cod_livro, l.isbn, l.titulo, l.ano_public,
       ed.nome AS editora, c.nome AS categoria,
       COALESCE(string_agg(a.nome, ', ' ORDER BY es.ordem), '') AS autores,
       (SELECT COUNT(*) FROM exemplar ex WHERE ex.cod_livro = l.cod_livro) AS exemplares,
       (SELECT COUNT(*) FROM exemplar ex
         WHERE ex.cod_livro = l.cod_livro AND ex.situacao = 'Disponivel') AS disponiveis
  FROM livro l
  JOIN editora   ed ON ed.cod_editora  = l.cod_editora
  JOIN categoria c  ON c.cod_categoria = l.cod_categoria
  LEFT JOIN escreve es ON es.cod_livro = l.cod_livro
  LEFT JOIN autor   a  ON a.cod_autor  = es.cod_autor
 GROUP BY l.cod_livro, ed.nome, c.nome
 ORDER BY l.titulo`

func handleHome(w http.ResponseWriter, r *http.Request) {
	data := map[string]any{"AcervoSQL": acervoSQL}
	if st, err := runQuery(r.Context(), statsSQL); err == nil && len(st.Rows) == 1 {
		stats := map[string]string{}
		for i, c := range st.Cols {
			stats[c] = deref(st.Rows[0][i])
		}
		data["Stats"] = stats
	}
	res, err := runQuery(r.Context(), acervoSQL)
	if err != nil {
		data["Err"] = dbError(err)
		render(w, "home.html", data)
		return
	}
	var livros []map[string]string
	cats := map[string]bool{}
	var catList []string
	for _, row := range res.Rows {
		m := map[string]string{}
		for i, c := range res.Cols {
			m[c] = deref(row[i])
		}
		livros = append(livros, m)
		if !cats[m["categoria"]] {
			cats[m["categoria"]] = true
			catList = append(catList, m["categoria"])
		}
	}
	sort.Strings(catList)
	data["Livros"] = livros
	data["Categorias"] = catList
	render(w, "home.html", data)
}

// badgeClass devolve a classe CSS de "etiqueta" para valores de situação.
func badgeClass(v string) string {
	switch v {
	case "Disponivel", "Ativo", "Devolvido":
		return "b-verde"
	case "Emprestado", "Em aberto":
		return "b-azul"
	case "Manutencao", "Inativo":
		return "b-amarelo"
	case "Extraviado", "Bloqueado", "ATRASADO":
		return "b-vermelho"
	case "Aluno", "Professor", "Servidor":
		return "b-cinza"
	}
	return ""
}

func handleReports(w http.ResponseWriter, r *http.Request) {
	reps := parseReports()
	for i := range reps {
		res, err := runQuery(r.Context(), strings.TrimSuffix(reps[i].SQL, ";"))
		if err != nil {
			reps[i].Err = dbError(err)
		}
		reps[i].Result = res
	}
	render(w, "reports.html", map[string]any{"Reports": reps})
}

func tableOr404(w http.ResponseWriter, r *http.Request) *Table {
	t := findTable(r.PathValue("table"))
	if t == nil {
		http.NotFound(w, r)
	}
	return t
}

type ListRow struct {
	Cells     []*string
	EditURL   template.URL
	DeleteURL template.URL
}

func handleList(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	data := map[string]any{"T": t, "Flash": popFlash(t.Name), "ListSQL": t.ListSQL}
	res, err := runQuery(r.Context(), t.ListSQL)
	if err != nil {
		data["Err"] = dbError(err)
		render(w, "list.html", data)
		return
	}
	var rows []ListRow
	for _, row := range res.Rows {
		q := url.Values{}
		for i, c := range res.Cols {
			if t.isPK(c) && row[i] != nil {
				q.Set(c, *row[i])
			}
		}
		rows = append(rows, ListRow{
			Cells:     row,
			EditURL:   template.URL("/t/" + t.Name + "/editar?" + q.Encode()),
			DeleteURL: template.URL("/t/" + t.Name + "/excluir?" + q.Encode()),
		})
	}
	data["Cols"] = res.Cols
	data["Rows"] = rows
	render(w, "list.html", data)
}
