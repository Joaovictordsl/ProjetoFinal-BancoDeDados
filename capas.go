package main

// Capas dos livros. A imagem é procurada uma única vez na Open Library
// (primeiro pelo ISBN, depois pela busca por título + autor) e gravada
// em static/capas/<isbn>.jpg. Nas próximas vezes sai direto do disco,
// então o sistema funciona sem internet depois da primeira visita.
// Se nada for encontrado, é desenhada uma capa padrão em SVG.

import (
	"context"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
)

const capasDir = "static/capas"

var (
	isbnRe     = regexp.MustCompile(`^[0-9X]{10,13}$`)
	capaLocks  sync.Map // isbn -> *sync.Mutex
	httpClient = &http.Client{Timeout: 8 * time.Second}
)

func handleCapa(w http.ResponseWriter, r *http.Request) {
	isbn := r.PathValue("isbn")
	if !isbnRe.MatchString(isbn) {
		http.NotFound(w, r)
		return
	}
	jpg := filepath.Join(capasDir, isbn+".jpg")
	miss := filepath.Join(capasDir, isbn+".sem-capa")

	mu, _ := capaLocks.LoadOrStore(isbn, &sync.Mutex{})
	mu.(*sync.Mutex).Lock()
	defer mu.(*sync.Mutex).Unlock()

	if _, err := os.Stat(jpg); err != nil {
		if _, err := os.Stat(miss); err != nil {
			img := buscarCapa(r.Context(), isbn)
			_ = os.MkdirAll(capasDir, 0o755)
			if img != nil {
				_ = os.WriteFile(jpg, img, 0o644)
			} else {
				_ = os.WriteFile(miss, nil, 0o644)
			}
		}
	}
	if _, err := os.Stat(jpg); err == nil {
		w.Header().Set("Cache-Control", "public, max-age=3600")
		http.ServeFile(w, r, jpg)
		return
	}
	capaPadrao(w, r, isbn)
}

func baixar(ctx context.Context, u string) []byte {
	req, err := http.NewRequestWithContext(ctx, "GET", u, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "biblioteca-trabalho-bd/1.0")
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, 5<<20))
	if err != nil || len(b) < 5000 { // imagens minúsculas são "capa em branco"
		return nil
	}
	return b
}

func buscarCapa(ctx context.Context, isbn string) []byte {
	if b := baixar(ctx, "https://covers.openlibrary.org/b/isbn/"+isbn+"-L.jpg?default=false"); b != nil {
		return b
	}
	var titulo, autor string
	_ = db.QueryRow(ctx, `SELECT l.titulo, COALESCE(a.nome, '')
  FROM livro l
  LEFT JOIN escreve es ON es.cod_livro = l.cod_livro AND es.ordem = 1
  LEFT JOIN autor a    ON a.cod_autor  = es.cod_autor
 WHERE l.isbn = $1`, isbn).Scan(&titulo, &autor)
	if titulo == "" {
		return nil
	}
	q := url.Values{"title": {titulo}, "fields": {"cover_i"}, "limit": {"5"}}
	if autor != "" {
		q.Set("author", autor)
	}
	req, _ := http.NewRequestWithContext(ctx, "GET", "https://openlibrary.org/search.json?"+q.Encode(), nil)
	req.Header.Set("User-Agent", "biblioteca-trabalho-bd/1.0")
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	var res struct {
		Docs []struct {
			CoverI int `json:"cover_i"`
		} `json:"docs"`
	}
	if json.NewDecoder(resp.Body).Decode(&res) != nil {
		return nil
	}
	for _, d := range res.Docs {
		if d.CoverI > 0 {
			if b := baixar(ctx, fmt.Sprintf("https://covers.openlibrary.org/b/id/%d-L.jpg", d.CoverI)); b != nil {
				return b
			}
		}
	}
	return nil
}

// capaPadrao desenha uma capa com o título do livro.
func capaPadrao(w http.ResponseWriter, r *http.Request, isbn string) {
	var titulo string
	_ = db.QueryRow(r.Context(), `SELECT titulo FROM livro WHERE isbn = $1`, isbn).Scan(&titulo)
	if titulo == "" {
		titulo = "Sem capa"
	}
	cores := [][2]string{{"#264653", "#2a9d8f"}, {"#3d2c8d", "#916bbf"}, {"#7f5539", "#b08968"}, {"#1d3557", "#457b9d"}, {"#6a040f", "#d00000"}}
	c := cores[int(isbn[len(isbn)-1])%len(cores)]
	var linhas []string
	atual := ""
	for _, p := range strings.Fields(titulo) {
		if len([]rune(atual+" "+p)) > 14 && atual != "" {
			linhas = append(linhas, atual)
			atual = p
		} else {
			atual = strings.TrimSpace(atual + " " + p)
		}
	}
	linhas = append(linhas, atual)
	var txt strings.Builder
	for i, l := range linhas {
		fmt.Fprintf(&txt, `<text x="100" y="%d" text-anchor="middle" font-family="Georgia, serif" font-size="20" fill="#fff">%s</text>`,
			120+i*26, html.EscapeString(l))
	}
	w.Header().Set("Content-Type", "image/svg+xml")
	fmt.Fprintf(w, `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 300" width="200" height="300">
<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>
<rect width="200" height="300" fill="url(#g)"/><rect x="12" y="12" width="176" height="276" fill="none" stroke="#fff" stroke-opacity=".35"/>
%s<text x="100" y="270" text-anchor="middle" font-family="sans-serif" font-size="11" fill="#fff" fill-opacity=".7">ISBN %s</text></svg>`,
		c[0], c[1], txt.String(), isbn)
}
