#!/bin/sh
# Recria o banco e grava em saidas/ os comandos SQL com suas saídas
# (útil para montar o PDF de entrega).
set -e
cd "$(dirname "$0")/.."
DB=${DB:-biblioteca}
mkdir -p saidas
./scripts/reset-db.sh > saidas/00_reset.txt 2>&1
psql -d "$DB" -c '\d+ editora' -c '\d+ categoria' -c '\d+ autor' -c '\d+ livro' \
     -c '\d+ escreve' -c '\d+ exemplar' -c '\d+ usuario' -c '\d+ emprestimo' > saidas/01_estrutura_tabelas.txt
for t in editora categoria autor livro escreve exemplar usuario emprestimo; do
  echo "SELECT * FROM $t;"; psql -d "$DB" -c "SELECT * FROM $t ORDER BY 1, 2;"
done > saidas/02_dados_iniciais.txt
psql -d "$DB" -e -f db/04_relatorios.sql > saidas/03_relatorios.txt 2>&1
psql -d "$DB" -e -f db/05_testes_triggers.sql > saidas/04_testes_triggers.txt 2>&1
echo "Arquivos gerados em saidas/:"; ls saidas
