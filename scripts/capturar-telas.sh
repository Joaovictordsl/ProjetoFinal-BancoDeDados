#!/bin/sh
# Tira prints do sistema (precisa dele rodando em localhost:8080 com o banco recém-criado).
set -e
cd "$(dirname "$0")/.."
CH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
B=http://localhost:8080
O=entrega
shot() { "$CH" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1.5 \
  --window-size=1280,${3:-860} --virtual-time-budget=4000 --screenshot="$O/$1" "$2" >/dev/null 2>&1; }
shot tela-acervo.png "$B/"
shot tela-form.png "$B/t/emprestimo/editar?cod_livro=4&num_exemplar=1&matricula=20222003&data_emprestimo=$(psql -X -d biblioteca -Atc "select data_emprestimo from emprestimo where matricula='20222003' and data_devolucao is null")&hora=14:45:00" 900
curl -s -X POST "$B/t/emprestimo/novo" -d "exemplar=2|1&matricula=20222003" \
  | sed 's|<head>|<head><base href="http://localhost:8080/">|' > "$O/erro.html"
shot tela-erro-trigger.png "file://$PWD/$O/erro.html" 900
rm -f "$O/erro.html"
curl -s -o /dev/null -X POST "$B/t/emprestimo/novo" -d "exemplar=2|1&matricula=20241008"
shot tela-emprestimos.png "$B/t/emprestimo" 900
shot tela-relatorios.png "$B/relatorios" 1300
ls -la $O/*.png
