#!/bin/sh
# Recria o banco "biblioteca" no PostgreSQL local e carrega schema, triggers e dados.
set -e
cd "$(dirname "$0")/.."
DB=${DB:-biblioteca}
dropdb --if-exists --force "$DB"
createdb "$DB"
for f in db/01_schema.sql db/02_triggers.sql db/03_seed.sql; do
  echo ">> $f"
  psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$f"
done
echo "Banco '$DB' pronto."
