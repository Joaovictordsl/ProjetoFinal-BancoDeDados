#!/usr/bin/env python3
"""Gera entrega/relatorio.html (documento final) a partir dos arquivos SQL,
executando cada etapa no PostgreSQL e capturando comandos e saídas.
Depois converta para PDF com scripts/gerar-pdf.sh.

Textos editáveis: entrega/textos/*.html (descrição, DER, MDR, sistema).
"""
import html
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
DB = os.environ.get("DB", "biblioteca")
OUT = os.path.join(ROOT, "entrega")
TXT = os.path.join(OUT, "textos")


def sh(cmd, inp=None):
    r = subprocess.run(cmd, input=inp, capture_output=True, text=True)
    return (r.stdout + r.stderr).rstrip()


def psql(*args, inp=None):
    return sh(["psql", "-X", "-d", DB, *args], inp)


LINHAS_POR_BLOCO = 58


def pre(text, cls="sql"):
    """Bloco monoespaçado legível. Textos longos são divididos em linhas em
    branco (entre comandos), para nenhum comando ser cortado por quebra de página."""
    text = text.strip("\n").rstrip()
    largura = max((len(l) for l in text.split("\n")), default=1)
    tam = max(7.0, min(9.0, 455 / (0.6 * largura)))
    quebra = "pre-wrap" if 0.6 * tam * largura > 455 else "pre"
    blocos, atual = [], []
    for par in text.split("\n\n"):
        linhas = par.split("\n")
        if atual and len(atual) + 1 + len(linhas) > LINHAS_POR_BLOCO:
            blocos.append(atual)
            atual = []
        if atual:
            atual.append("")
        atual.extend(linhas)
        while len(atual) > LINHAS_POR_BLOCO:
            blocos.append(atual[:LINHAS_POR_BLOCO])
            atual = atual[LINHAS_POR_BLOCO:]
    if atual:
        blocos.append(atual)
    return "".join(
        f'<pre class="{cls}" style="font-size:{tam:.1f}pt;white-space:{quebra}">{html.escape(chr(10).join(b))}</pre>'
        for b in blocos)


SEP = "\x1f"


def tabela(sql):
    """Executa a consulta e devolve o resultado como tabela (saída do psql)."""
    r = subprocess.run(["psql", "-X", "-d", DB, "-A", "-F", SEP, "-P", "null=NULL", "-c", sql],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return pre(r.stdout + r.stderr, "out")
    linhas = r.stdout.rstrip("\n").split("\n")
    cab, corpo, rodape = linhas[0].split(SEP), linhas[1:-1], linhas[-1]
    th = "".join(f"<th>{html.escape(c)}</th>" for c in cab)
    trs = "".join("<tr>" + "".join(f"<td>{html.escape(c)}</td>" for c in l.split(SEP)) + "</tr>" for l in corpo)
    rodape = rodape.replace("rows", "linhas").replace("row", "linha")
    return f'<table class="res"><thead><tr>{th}</tr></thead><tbody>{trs}</tbody></table><p class="fonte">{html.escape(rodape)}</p>'


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def sql_doc(path):
    """Conteúdo do script para o documento, sem o cabeçalho com o nome do arquivo."""
    linhas = read(path).split("\n")
    i = 0
    while i < len(linhas) and (linhas[i].startswith("--") or not linhas[i].strip()):
        i += 1
    return "\n".join(linhas[i:])


def limpa(saida):
    """Tira o prefixo 'psql:arquivo.sql:N:' das mensagens do psql."""
    return re.sub(r"psql:[^:]+\.sql:\d+: ", "", saida)


def texto(nome):
    return read(os.path.join(TXT, nome))


# ---------------------------------------------------------------- banco
sh(["dropdb", "--if-exists", "--force", DB])
sh(["createdb", DB])
out_schema = limpa(psql("-f", "db/01_schema.sql"))
out_trig = psql("-f", "db/02_triggers.sql")
out_seed = psql("-f", "db/03_seed.sql")
SQL_COLUNAS = """SELECT column_name AS coluna, data_type AS tipo,
       character_maximum_length AS tamanho, is_nullable AS aceita_nulo,
       column_default AS valor_padrao
  FROM information_schema.columns
 WHERE table_name = '{t}'
 ORDER BY ordinal_position;"""
SQL_RESTRICOES = """SELECT conname AS restricao,
       CASE contype WHEN 'p' THEN 'PRIMARY KEY' WHEN 'f' THEN 'FOREIGN KEY'
                    WHEN 'u' THEN 'UNIQUE' WHEN 'c' THEN 'CHECK' END AS tipo,
       pg_get_constraintdef(oid) AS definicao
  FROM pg_constraint
 WHERE conrelid = '{t}'::regclass
 ORDER BY contype DESC, conname;"""
out_estrutura = [(t, tabela(SQL_COLUNAS.format(t=t)), tabela(SQL_RESTRICOES.format(t=t))) for t in
                 ["editora", "categoria", "autor", "livro", "escreve",
                  "exemplar", "usuario", "emprestimo"]]
out_trg_list = tabela("""SELECT event_object_table AS tabela, trigger_name AS gatilho,
       action_timing AS momento, string_agg(event_manipulation, ', ') AS eventos
  FROM information_schema.triggers
 GROUP BY 1, 2, 3 ORDER BY 1, 2;""")
out_testes = limpa(psql("-e", "-f", "db/05_testes_triggers.sql"))

tabelas = ["editora", "categoria", "autor", "livro", "escreve", "exemplar", "usuario", "emprestimo"]
contagem = tabela(" UNION ALL ".join(
    f"SELECT '{t}' AS tabela, COUNT(*) AS registros FROM {t}" for t in tabelas) + ";")
dados = []
for t in tabelas:
    cmd = f"SELECT * FROM {t} ORDER BY 1, 2;"
    dados.append((t, cmd, tabela(cmd)))

rel_src = read("db/04_relatorios.sql")
relatorios = []
for parte in rel_src.split("-- @titulo:")[1:]:
    linhas = parte.split("\n")
    titulo = re.sub(r"^\d+\.\s*", "", linhas[0].strip())
    desc, corpo = "", []
    for l in linhas[1:]:
        if l.startswith("-- @descricao:"):
            desc = l.replace("-- @descricao:", "").strip()
        else:
            corpo.append(l)
    sql = "\n".join(corpo).strip()
    relatorios.append((titulo, desc, sql, tabela(sql)))

# testes separados por bloco de comentário para ficar legível
# ---------------------------------------------------------------- html
der_img = "der.png" if os.path.exists(os.path.join(ROOT, "der.png")) else None
if der_img:
    der_html = '<figure><p class="legenda">Figura 1 – Diagrama Entidade-Relacionamento do BD Biblioteca</p><img src="../der.png" class="der" alt="DER"><p class="fonte">Fonte: elaborado pelos autores na ferramenta DIA.</p></figure>'
else:
    der_html = '<div class="placeholder">[ INSERIR AQUI A IMAGEM DO DER EXPORTADA DO DIA ]<br><small>salve o PNG como <code>der.png</code> na pasta do projeto e rode o gerador de novo</small></div>'

shots = [
    ("tela-acervo.png", "Página inicial (Acervo): livros com capa, autores e exemplares disponíveis."),
    ("tela-emprestimos.png", "Listagem de empréstimos, com o SQL executado após uma inclusão."),
    ("tela-erro-trigger.png", "Inclusão recusada pelo banco: o trigger T4 bloqueia usuário com atraso."),
    ("tela-form.png", "Formulário de alteração de empréstimo (registro de devolução)."),
    ("tela-relatorios.png", "Página de relatórios: SQL e resultado de cada consulta."),
]
shots_html = "".join(
    f'<figure><p class="legenda">Figura {i} – {html.escape(c.rstrip("."))}</p><img src="{f}" class="tela"><p class="fonte">Fonte: elaborado pelos autores.</p></figure>'
    for i, (f, c) in enumerate([x for x in shots if os.path.exists(os.path.join(OUT, x[0]))], start=2))

dados_html = "".join(f'<div class="junto"><h4>Tabela {t}</h4>{pre(cmd)}{out}</div>' for t, cmd, out in dados)
rel_html = "".join(
    f'<div class="junto"><h3>6.{i} {html.escape(t)}</h3><p>{html.escape(d)}</p><p class="rot">Comando:</p>{pre(s)}</div><div class="junto"><p class="rot">Saída:</p>{o}</div>'
    for i, (t, d, s, o) in enumerate(relatorios, start=1))

doc = f"""<!doctype html>
<html lang="pt-br"><head><meta charset="utf-8">
<title>Trabalho Prático BD I e LBD I — BD Biblioteca</title>
<style>
  /* formatação ABNT: A4, margens 3/2 cm, Times New Roman 12, entrelinha 1,5, texto justificado */
  @page {{ size: A4; margin: 3cm 2cm 2cm 3cm; }}
  body {{ font-family: "Times New Roman", Times, serif; font-size: 12pt; line-height: 1.5; color: #000; }}
  p, li {{ text-align: justify; }}
  p {{ text-indent: 1.25cm; margin: 0 0 6pt; }}
  h1, h2, h3, h4 {{ font-size: 12pt; font-weight: bold; color: #000; margin: 18pt 0 8pt; }}
  h2 {{ text-transform: uppercase; }}
  h4 {{ font-weight: normal; font-style: italic; }}
  pre {{ font-family: "Courier New", Courier, monospace; line-height: 1.2; white-space: pre; overflow: hidden;
        border: 0.5pt solid #000; padding: 5pt 6pt; margin: 3pt 0 10pt; background: none; text-indent: 0; }}
  .rot {{ font-weight: bold; text-indent: 0; margin: 8pt 0 2pt; page-break-after: avoid; }}
  pre, figure, tr {{ page-break-inside: avoid; break-inside: avoid; }}
  pre + pre {{ margin-top: -4pt; border-top-style: dashed; }}
  h2, h3, h4, .legenda {{ page-break-after: avoid; break-after: avoid; }}
  table.res {{ font-size: 9pt; }}
  .junto {{ page-break-inside: avoid; break-inside: avoid; }}
  table.res td {{ overflow-wrap: break-word; word-break: normal; }}
  table.res td:last-child {{ overflow-wrap: anywhere; }}
  table.res td, table.res th {{ padding: 2pt 4pt; }}
  table.res + .fonte {{ margin-top: -8pt; }}
  table {{ border-collapse: collapse; width: 100%; font-size: 10pt; line-height: 1.2; margin: 4pt 0 12pt; }}
  th, td {{ border: 0.5pt solid #000; padding: 3pt 5pt; text-align: left; vertical-align: top; background: none; }}
  th {{ font-weight: bold; }}
  .legenda {{ font-size: 10pt; text-align: center; text-indent: 0; margin: 10pt 0 3pt; line-height: 1.2; }}
  .fonte {{ font-size: 10pt; text-indent: 0; margin: 2pt 0 12pt; text-align: left; }}
  .capa {{ height: 24cm; display: flex; flex-direction: column; justify-content: space-between; text-align: center; page-break-after: always; }}
  .capa p {{ text-indent: 0; text-align: center; }}
  /* margens 3 cm (esq.) e 2 cm (dir.) deslocam o centro 0,5 cm para a direita; a capa compensa */
  .capa {{ margin-left: -0.5cm; margin-right: 0.5cm; }}
  .capa img {{ height: 60px; }}
  .capa .titulo {{ font-size: 14pt; font-weight: bold; text-transform: uppercase; margin: 0; }}
  .capa .subtitulo {{ font-size: 12pt; font-weight: bold; margin: 6pt 0 0; }}
  .quebra {{ page-break-before: always; }}
  .placeholder {{ border: 1pt dashed #000; padding: 70px 20px; text-align: center; font-weight: bold; margin: 10px 0; }}
  img.der, img.tela {{ width: 100%; border: 0.5pt solid #000; display: block; }}
  figure {{ margin: 0; page-break-inside: avoid; }}
  .video {{ border: 0.5pt solid #000; padding: 10pt; text-indent: 0; }}
  code {{ font-family: "Courier New", Courier, monospace; font-size: 11pt; }}
</style></head><body>

<section class="capa">
  <div><img src="../static/img/logo-ufcimg.png" alt="UFCIMG"><br>
  Universidade Federal de Ciência e Inovação de Minas Gerais<br>
  Engenharia de Computação — Banco de Dados I e Laboratório de Banco de Dados I<br>
  Prof. Evandrino G. Barros — 2º semestre de 2026</div>
  <div><p class="titulo">Trabalho Prático</p><p class="subtitulo">Sistema de Biblioteca</p></div>
  <div><b>Alunos:</b><br>João Victor de Sousa Lima<br>Matheus Saad</div>
  <div>Belo Horizonte<br>2026</div>
</section>

<h2>Sumário</h2>
<ol>
<li>Descrição textual do banco de dados</li>
<li>Diagrama Entidade-Relacionamento (DER)</li>
<li>Construção do banco relacional (MDR, DDL e gatilhos)</li>
<li>Povoamento do banco de dados</li>
<li>Sistema de informação Web</li>
<li>Relatórios (consultas SQL e resultados)</li>
<li>Link do vídeo</li>
</ol>

<h2 class="quebra">1. Descrição textual do banco de dados: BD Biblioteca</h2>
<div class="descricao">{texto("1_descricao.html")}</div>

<h2 class="quebra">2. Diagrama Entidade-Relacionamento (DER)</h2>
{der_html}
{texto("2_der.html")}

<h2 class="quebra">3. Construção do banco de dados relacional</h2>
{texto("3_mdr.html")}

<h3>3.3 Comandos DDL</h3>
<p class="rot">Comando:</p>{pre(sql_doc("db/01_schema.sql"))}
<p class="rot">Saída:</p>{pre(out_schema, "out")}
<p class="rot">Estrutura criada. Para cada tabela foram executadas as consultas abaixo ao catálogo do PostgreSQL (trocando o nome da tabela):</p>{pre(SQL_COLUNAS.format(t="editora"))}{pre(SQL_RESTRICOES.format(t="editora"))}
{"".join(f'<div class="junto"><h4>Tabela {t}: colunas</h4>{c}</div><div class="junto"><h4>Tabela {t}: restrições</h4>{r}</div>' for t, c, r in out_estrutura)}

<h3>3.4 Gatilhos</h3>
{texto("3_triggers.html")}
<p class="rot">Comando:</p>{pre(sql_doc("db/02_triggers.sql"))}
<p class="rot">Saída:</p>{pre(out_trig, "out")}
<p class="rot">Gatilhos registrados no banco (consulta a information_schema.triggers):</p>{out_trg_list}

<h3>3.5 Testes das regras de negócio</h3>
<p>Cada gatilho e várias restrições DDL são exercitados dentro de uma transação desfeita no final (ROLLBACK). As linhas <code>ERROR</code> são as recusas esperadas do banco.</p>
{pre(out_testes, "out")}

<h2 class="quebra">4. Povoamento do banco de dados</h2>
<p>A carga usa datas relativas a <code>CURRENT_DATE</code>, para que atrasos e multas façam sentido no dia em que o script roda. O número dos exemplares, a data prevista, a multa e a situação dos exemplares não são informados nos INSERTs: são preenchidos pelos gatilhos T1, T2, T6 e T7.</p>
<p class="rot">Comando:</p>{pre(sql_doc("db/03_seed.sql"))}
<p class="rot">Saída:</p>{pre(out_seed, "out")}
<p class="rot">Quantidade de registros por tabela (mínimo exigido: 5):</p>{contagem}
<h3>Conteúdo das tabelas após o povoamento</h3>
{dados_html}

<h2 class="quebra">5. Sistema de informação Web</h2>
{texto("5_sistema.html")}
{shots_html}

<h2 class="quebra">6. Relatórios</h2>
<p>As cinco consultas abaixo também estão disponíveis na página <b>Relatórios</b> do sistema, que executa cada uma e mostra o SQL e o resultado. As saídas abaixo foram obtidas no psql com os dados iniciais.</p>
{rel_html}

<h2 class="quebra">7. Vídeo de apresentação do sistema</h2>
<div class="video">Link do vídeo: <b><a href="{html.escape(os.environ.get("VIDEO_URL", ""))}">{html.escape(os.environ.get("VIDEO_URL", "[COLE AQUI O LINK DO VÍDEO]"))}</a></b></div>

</body></html>"""

doc = re.sub(r'(<h2[^>]*>)(\d)\. ', r'\1\2 ', doc)
with open(os.path.join(OUT, "relatorio.html"), "w", encoding="utf-8") as f:
    f.write(doc)
print("ok: entrega/relatorio.html")
