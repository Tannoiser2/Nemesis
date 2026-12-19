#!/bin/bash
# Esporta il gioco (Godot web) in build/web con la pagina d'avvio, le immagini e i font.
# Uso: tools/costruisci_web.sh [comando godot]
set -e
cd "$(dirname "$0")/.."
GODOT=${1:-godot}
rm -rf build/web
mkdir -p build/web/img
touch build/.gdignore
$GODOT --headless --path . --import >/dev/null 2>&1 || true
$GODOT --headless --path . --export-release "Web" build/web/index.html
test -f build/web/index.pck
cp -r web/font web/js build/web/
cp web/telefono.html build/web/
cp -r web/img/carte web/img/ritratti build/web/img/
cp web/img/*.webp build/web/img/
cp assets/segnalini/copertina.webp build/web/img/
V=$(date -u +%Y%m%d%H%M)
sed -i "s/__VERSIONE__/$V/g" build/web/index.html build/web/telefono.html
sed -i -E "s#(from '\./[a-z_]+\.js)'#\\1?v=$V'#g" build/web/js/*.js
touch build/web/.nojekyll
echo "Pronto in build/web"
