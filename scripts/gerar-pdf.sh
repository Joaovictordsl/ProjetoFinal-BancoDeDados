#!/bin/sh
# Monta entrega/relatorio.html (recria o banco) e converte para PDF.
# Uso: VIDEO_URL="https://youtu.be/..." ./scripts/gerar-pdf.sh
set -e
cd "$(dirname "$0")/.."
python3 scripts/gerar_documento.py
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu \
  --no-pdf-header-footer --virtual-time-budget=5000 \
  --print-to-pdf="$PWD/entrega/TP_BD_Biblioteca.pdf" "file://$PWD/entrega/relatorio.html" >/dev/null 2>&1
echo "PDF: entrega/TP_BD_Biblioteca.pdf"
