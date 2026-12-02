package main

// Descrição de cada tabela usada pelas telas de cadastro (CRUD).
// Os comandos INSERT/UPDATE/DELETE são montados em crud.go a partir
// destas descrições; as consultas de listagem (ListSQL) e de opções
// das chaves estrangeiras (OptionsSQL) são SQL escrito à mão.

type Field struct {
	Name     string   // nome lógico do campo no formulário
	Cols     []string // colunas no banco (mais de uma = FK composta)
	Label    string
	Kind     string   // text, int, date, time, number, select, fk
	Options  []string // para Kind = select
	OptSQL   string   // para Kind = fk: SELECT valor, rotulo
	Required bool
	Auto     bool   // gerado pelo banco (serial/trigger): não aparece na inclusão
	Hint     string // texto de ajuda abaixo do campo
}

func (f Field) columns() []string {
	if len(f.Cols) > 0 {
		return f.Cols
	}
	return []string{f.Name}
}

type Table struct {
	Name    string
	Title   string
	Desc    string
	PK      []string
	Fields  []Field
	ListSQL string
}

func (t *Table) isPK(col string) bool {
	for _, p := range t.PK {
		if p == col {
			return true
		}
	}
	return false
}

func (t *Table) pkField(col string) Field {
	for _, f := range t.Fields {
		for _, c := range f.columns() {
			if c == col {
				if len(f.columns()) == 1 {
					return f
				}
				return Field{Name: col, Kind: "int"}
			}
		}
	}
	return Field{Name: col, Kind: "text"}
}

var tables = []*Table{
	{
		Name:  "editora",
		Title: "Editoras",
		Desc:  "Entidade forte. Nome é UNIQUE.",
		PK:    []string{"cod_editora"},
		Fields: []Field{
			{Name: "cod_editora", Label: "Código", Kind: "int", Auto: true},
			{Name: "nome", Label: "Nome", Kind: "text", Required: true},
			{Name: "cidade", Label: "Cidade", Kind: "text", Required: true},
		},
		ListSQL: `SELECT ed.cod_editora, ed.nome, ed.cidade,
       (SELECT COUNT(*) FROM livro l WHERE l.cod_editora = ed.cod_editora) AS livros
  FROM editora ed
 ORDER BY ed.nome`,
	},
	{
		Name:  "categoria",
		Title: "Categorias",
		Desc:  "Entidade forte. Nome é UNIQUE.",
		PK:    []string{"cod_categoria"},
		Fields: []Field{
			{Name: "cod_categoria", Label: "Código", Kind: "int", Auto: true},
			{Name: "nome", Label: "Nome", Kind: "text", Required: true},
		},
		ListSQL: `SELECT c.cod_categoria, c.nome,
       (SELECT COUNT(*) FROM livro l WHERE l.cod_categoria = c.cod_categoria) AS livros
  FROM categoria c
 ORDER BY c.nome`,
	},
	{
		Name:  "autor",
		Title: "Autores",
		Desc:  "Entidade forte.",
		PK:    []string{"cod_autor"},
		Fields: []Field{
			{Name: "cod_autor", Label: "Código", Kind: "int", Auto: true},
			{Name: "nome", Label: "Nome", Kind: "text", Required: true},
			{Name: "nacionalidade", Label: "Nacionalidade", Kind: "text"},
		},
		ListSQL: `SELECT a.cod_autor, a.nome, a.nacionalidade
  FROM autor a
 ORDER BY a.nome`,
	},
	{
		Name:  "livro",
		Title: "Livros",
		Desc:  "FK para editora (publica, 1:N) e categoria (classifica, 1:N). ISBN UNIQUE com CHECK de formato; ano entre 1450 e 2100.",
		PK:    []string{"cod_livro"},
		Fields: []Field{
			{Name: "cod_livro", Label: "Código", Kind: "int", Auto: true},
			{Name: "isbn", Label: "ISBN", Kind: "text", Required: true, Hint: "10 ou 13 dígitos, sem traços"},
			{Name: "titulo", Label: "Título", Kind: "text", Required: true},
			{Name: "ano_public", Label: "Ano de publicação", Kind: "int", Required: true},
			{Name: "cod_editora", Label: "Editora", Kind: "fk", Required: true,
				OptSQL: `SELECT cod_editora::text, nome FROM editora ORDER BY nome`},
			{Name: "cod_categoria", Label: "Categoria", Kind: "fk", Required: true,
				OptSQL: `SELECT cod_categoria::text, nome FROM categoria ORDER BY nome`},
		},
		ListSQL: `SELECT l.isbn AS capa, l.cod_livro, l.isbn, l.titulo, l.ano_public,
       ed.nome AS editora, c.nome AS categoria
  FROM livro l
  JOIN editora   ed ON ed.cod_editora  = l.cod_editora
  JOIN categoria c  ON c.cod_categoria = l.cod_categoria
 ORDER BY l.titulo`,
	},
	{
		Name:  "escreve",
		Title: "Autoria (escreve)",
		Desc:  "Relacionamento N:N entre livro e autor, com o atributo Ordem. PK (cod_livro, cod_autor); UNIQUE (cod_livro, ordem).",
		PK:    []string{"cod_livro", "cod_autor"},
		Fields: []Field{
			{Name: "cod_livro", Label: "Livro", Kind: "fk", Required: true,
				OptSQL: `SELECT cod_livro::text, titulo FROM livro ORDER BY titulo`},
			{Name: "cod_autor", Label: "Autor", Kind: "fk", Required: true,
				OptSQL: `SELECT cod_autor::text, nome FROM autor ORDER BY nome`},
			{Name: "ordem", Label: "Ordem", Kind: "int", Required: true, Hint: "1 = autor principal"},
		},
		ListSQL: `SELECT l.isbn AS capa, es.cod_livro, es.cod_autor, l.titulo, a.nome AS autor, es.ordem
  FROM escreve es
  JOIN livro l ON l.cod_livro = es.cod_livro
  JOIN autor a ON a.cod_autor = es.cod_autor
 ORDER BY l.titulo, es.ordem`,
	},
	{
		Name:  "exemplar",
		Title: "Exemplares",
		Desc:  "Entidade fraca de livro. Num_Exemplar é gerado pelo trigger T1 (1, 2, 3... por livro). A situação 'Emprestado' é controlada pelos triggers T7/T8.",
		PK:    []string{"cod_livro", "num_exemplar"},
		Fields: []Field{
			{Name: "cod_livro", Label: "Livro", Kind: "fk", Required: true,
				OptSQL: `SELECT cod_livro::text, titulo FROM livro ORDER BY titulo`},
			{Name: "num_exemplar", Label: "Nº do exemplar", Kind: "int", Auto: true},
			{Name: "data_aquisicao", Label: "Data de aquisição", Kind: "date", Hint: "em branco = hoje"},
			{Name: "situacao", Label: "Situação", Kind: "select",
				Options: []string{"Disponivel", "Manutencao", "Extraviado", "Emprestado"}},
		},
		ListSQL: `SELECT l.isbn AS capa, ex.cod_livro, ex.num_exemplar, l.titulo, ex.data_aquisicao, ex.situacao
  FROM exemplar ex
  JOIN livro l ON l.cod_livro = ex.cod_livro
 ORDER BY l.titulo, ex.num_exemplar`,
	},
	{
		Name:  "usuario",
		Title: "Usuários",
		Desc:  "Entidade forte. Matrícula só com dígitos; e-mail UNIQUE com CHECK de formato; tipo e situação com CHECK de domínio.",
		PK:    []string{"matricula"},
		Fields: []Field{
			{Name: "matricula", Label: "Matrícula", Kind: "text", Required: true, Hint: "4 a 12 dígitos"},
			{Name: "nome", Label: "Nome", Kind: "text", Required: true},
			{Name: "email", Label: "E-mail", Kind: "text", Required: true},
			{Name: "telefone", Label: "Telefone", Kind: "text"},
			{Name: "tipo", Label: "Tipo", Kind: "select", Required: true, Options: []string{"Aluno", "Professor", "Servidor"}},
			{Name: "situacao", Label: "Situação", Kind: "select", Required: true, Options: []string{"Ativo", "Bloqueado", "Inativo"}},
		},
		ListSQL: `SELECT u.matricula, u.nome, u.email, u.telefone, u.tipo, u.situacao,
       (SELECT COUNT(*) FROM emprestimo e
         WHERE e.matricula = u.matricula AND e.data_devolucao IS NULL) AS em_aberto
  FROM usuario u
 ORDER BY u.nome`,
	},
	{
		Name:  "emprestimo",
		Title: "Empréstimos",
		Desc:  "Entidade fraca de exemplar e usuário; chave parcial (data, hora). Triggers: T2 calcula a data prevista, T3/T4/T5 validam o empréstimo, T6 calcula a multa na devolução e T7 atualiza o exemplar. Para devolver, edite e preencha a data de devolução.",
		PK:    []string{"cod_livro", "num_exemplar", "matricula", "data_emprestimo", "hora"},
		Fields: []Field{
			{Name: "exemplar", Cols: []string{"cod_livro", "num_exemplar"}, Label: "Exemplar", Kind: "fk", Required: true,
				OptSQL: `SELECT ex.cod_livro || '|' || ex.num_exemplar,
       l.titulo || ' — exemplar ' || ex.num_exemplar || ' (' || ex.situacao || ')'
  FROM exemplar ex JOIN livro l ON l.cod_livro = ex.cod_livro
 ORDER BY l.titulo, ex.num_exemplar`},
			{Name: "matricula", Label: "Usuário", Kind: "fk", Required: true,
				OptSQL: `SELECT matricula, nome || ' (' || tipo || ', ' || situacao || ')' FROM usuario ORDER BY nome`},
			{Name: "data_emprestimo", Label: "Data do empréstimo", Kind: "date", Hint: "em branco = hoje"},
			{Name: "hora", Label: "Hora", Kind: "time", Hint: "em branco = agora"},
			{Name: "data_prevista", Label: "Data prevista", Kind: "date", Hint: "em branco = calculada pelo trigger T2"},
			{Name: "data_devolucao", Label: "Data de devolução", Kind: "date", Hint: "preencha para registrar a devolução"},
			{Name: "multa", Label: "Multa (R$)", Kind: "number", Auto: true},
		},
		ListSQL: `SELECT l.isbn AS capa, emp.cod_livro, emp.num_exemplar, emp.matricula, emp.data_emprestimo, emp.hora,
       l.titulo, u.nome AS usuario, emp.data_prevista, emp.data_devolucao, emp.multa,
       CASE WHEN emp.data_devolucao IS NOT NULL THEN 'Devolvido'
            WHEN emp.data_prevista < CURRENT_DATE THEN 'ATRASADO'
            ELSE 'Em aberto' END AS status
  FROM emprestimo emp
  JOIN livro   l ON l.cod_livro = emp.cod_livro
  JOIN usuario u ON u.matricula = emp.matricula
 ORDER BY emp.data_emprestimo DESC, emp.hora DESC`,
	},
}

func findTable(name string) *Table {
	for _, t := range tables {
		if t.Name == name {
			return t
		}
	}
	return nil
}
