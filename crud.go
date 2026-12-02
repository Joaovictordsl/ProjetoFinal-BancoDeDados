package main

import (
	"fmt"
	"net/http"
	"net/url"
	"strings"
)

// Inclusão, alteração e remoção. Os comandos SQL são montados com
// parâmetros ($1, $2, ...) e o comando executado é mostrado na tela.

type Opt struct{ Value, Label string }

type FormField struct {
	Field
	Value    string
	ReadOnly bool
	Opts     []Opt
}

func pkFromQuery(t *Table, q url.Values) (url.Values, error) {
	pk := url.Values{}
	for _, c := range t.PK {
		v := q.Get(c)
		if v == "" {
			return nil, fmt.Errorf("chave primária incompleta: falta %s", c)
		}
		pk.Set(c, v)
	}
	return pk, nil
}

func (t *Table) fieldHasPK(f Field) bool {
	for _, c := range f.columns() {
		if t.isPK(c) {
			return true
		}
	}
	return false
}

func buildForm(r *http.Request, t *Table, editing bool, values map[string]string) ([]FormField, error) {
	var out []FormField
	for _, f := range t.Fields {
		if f.Auto && !editing {
			continue
		}
		ff := FormField{Field: f, Value: values[f.Name]}
		ff.ReadOnly = editing && (f.Auto || t.fieldHasPK(f))
		if f.Kind == "fk" && !ff.ReadOnly {
			res, err := runQuery(r.Context(), f.OptSQL)
			if err != nil {
				return nil, err
			}
			for _, row := range res.Rows {
				ff.Opts = append(ff.Opts, Opt{Value: deref(row[0]), Label: deref(row[1])})
			}
		}
		if f.Kind == "fk" && ff.ReadOnly {
			ff.Kind = "text"
		}
		out = append(out, ff)
	}
	return out, nil
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func formValues(r *http.Request, t *Table) map[string]string {
	vals := map[string]string{}
	for _, f := range t.Fields {
		vals[f.Name] = strings.TrimSpace(r.FormValue(f.Name))
	}
	return vals
}

// splitField converte o valor do formulário em valores de coluna
// (FK composta chega como "cod_livro|num_exemplar").
func splitField(f Field, v string) []string {
	cols := f.columns()
	if len(cols) == 1 {
		return []string{v}
	}
	parts := strings.Split(v, "|")
	for len(parts) < len(cols) {
		parts = append(parts, "")
	}
	return parts
}

func renderForm(w http.ResponseWriter, r *http.Request, t *Table, editing bool, vals map[string]string, pk url.Values, errMsg, sql string) {
	fields, err := buildForm(r, t, editing, vals)
	if err != nil {
		errMsg = dbError(err)
	}
	action := "/t/" + t.Name + "/novo"
	if editing {
		action = "/t/" + t.Name + "/editar?" + pk.Encode()
	}
	render(w, "form.html", map[string]any{
		"T": t, "Fields": fields, "Editing": editing, "Action": action,
		"Err": errMsg, "SQL": sql,
	})
}

func handleNewForm(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	renderForm(w, r, t, false, map[string]string{}, nil, "", "")
}

func handleInsert(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	vals := formValues(r, t)
	var cols, ph []string
	var args []any
	for _, f := range t.Fields {
		if f.Auto || vals[f.Name] == "" {
			continue // campo vazio: o banco usa DEFAULT ou o trigger preenche
		}
		for i, v := range splitField(f, vals[f.Name]) {
			cols = append(cols, f.columns()[i])
			args = append(args, v)
			ph = append(ph, fmt.Sprintf("$%d", len(args)))
		}
	}
	sql := "INSERT INTO " + t.Name + " DEFAULT VALUES"
	if len(cols) > 0 {
		sql = fmt.Sprintf("INSERT INTO %s (%s)\nVALUES (%s)", t.Name, strings.Join(cols, ", "), strings.Join(ph, ", "))
	}
	shown := showSQL(sql, args)
	if _, err := db.Exec(r.Context(), sql, args...); err != nil {
		renderForm(w, r, t, false, vals, nil, dbError(err), shown)
		return
	}
	setFlash(t.Name, &Flash{OK: true, Msg: "Registro incluído.", SQL: shown})
	http.Redirect(w, r, "/t/"+t.Name, http.StatusSeeOther)
}

func whereClause(t *Table, pk url.Values, args *[]any) string {
	var conds []string
	for _, c := range t.PK {
		*args = append(*args, pk.Get(c))
		conds = append(conds, fmt.Sprintf("%s = $%d", c, len(*args)))
	}
	return strings.Join(conds, " AND ")
}

func handleEditForm(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	pk, err := pkFromQuery(t, r.URL.Query())
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	var cols []string
	for _, f := range t.Fields {
		cols = append(cols, f.columns()...)
	}
	var args []any
	sql := fmt.Sprintf("SELECT %s FROM %s WHERE %s", strings.Join(cols, ", "), t.Name, whereClause(t, pk, &args))
	res, err := runQuery(r.Context(), sql, args...)
	if err != nil || len(res.Rows) == 0 {
		msg := "Registro não encontrado."
		if err != nil {
			msg = dbError(err)
		}
		setFlash(t.Name, &Flash{Msg: msg})
		http.Redirect(w, r, "/t/"+t.Name, http.StatusSeeOther)
		return
	}
	vals := map[string]string{}
	i := 0
	for _, f := range t.Fields {
		var parts []string
		for range f.columns() {
			parts = append(parts, deref(res.Rows[0][i]))
			i++
		}
		vals[f.Name] = strings.Join(parts, "|")
	}
	renderForm(w, r, t, true, vals, pk, "", "")
}

func handleUpdate(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	pk, err := pkFromQuery(t, r.URL.Query())
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	vals := formValues(r, t)
	var sets []string
	var args []any
	for _, f := range t.Fields {
		if f.Auto || t.fieldHasPK(f) {
			continue
		}
		for i, v := range splitField(f, vals[f.Name]) {
			if v == "" {
				args = append(args, nil) // campo vazio vira NULL
			} else {
				args = append(args, v)
			}
			sets = append(sets, fmt.Sprintf("%s = $%d", f.columns()[i], len(args)))
		}
	}
	if len(sets) == 0 {
		setFlash(t.Name, &Flash{Msg: "Esta tabela não tem campos alteráveis fora da chave primária."})
		http.Redirect(w, r, "/t/"+t.Name, http.StatusSeeOther)
		return
	}
	sql := fmt.Sprintf("UPDATE %s\n   SET %s\n WHERE %s", t.Name, strings.Join(sets, ",\n       "), whereClause(t, pk, &args))
	shown := showSQL(sql, args)
	tag, err := db.Exec(r.Context(), sql, args...)
	if err != nil {
		// recarrega os campos somente-leitura a partir da chave
		for _, f := range t.Fields {
			if t.fieldHasPK(f) {
				var parts []string
				for _, c := range f.columns() {
					parts = append(parts, pk.Get(c))
				}
				vals[f.Name] = strings.Join(parts, "|")
			}
		}
		renderForm(w, r, t, true, vals, pk, dbError(err), shown)
		return
	}
	msg := fmt.Sprintf("Registro alterado (%d linha).", tag.RowsAffected())
	setFlash(t.Name, &Flash{OK: tag.RowsAffected() > 0, Msg: msg, SQL: shown})
	http.Redirect(w, r, "/t/"+t.Name, http.StatusSeeOther)
}

func handleDelete(w http.ResponseWriter, r *http.Request) {
	t := tableOr404(w, r)
	if t == nil {
		return
	}
	pk, err := pkFromQuery(t, r.URL.Query())
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	var args []any
	sql := fmt.Sprintf("DELETE FROM %s\n WHERE %s", t.Name, whereClause(t, pk, &args))
	shown := showSQL(sql, args)
	tag, err := db.Exec(r.Context(), sql, args...)
	if err != nil {
		setFlash(t.Name, &Flash{Msg: dbError(err), SQL: shown})
	} else {
		setFlash(t.Name, &Flash{OK: tag.RowsAffected() > 0, Msg: fmt.Sprintf("Registro removido (%d linha).", tag.RowsAffected()), SQL: shown})
	}
	http.Redirect(w, r, "/t/"+t.Name, http.StatusSeeOther)
}
