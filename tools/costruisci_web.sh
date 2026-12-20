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
# mappa del telefono: stanze, corridoi e segnalini
mkdir -p build/web/img/stanze build/web/img/corridoi build/web/img/seg
cp assets/stanze_it/*.webp build/web/img/stanze/
cp assets/corridoi/*.webp build/web/img/corridoi/
cp assets/segnalini/fig_*.webp assets/segnalini/neo_fig_*.webp assets/segnalini/sicurezza.webp build/web/img/seg/
python3 - <<'PY'
import json
d = json.load(open('dati/carte.json'))
out = {s['id']: {'img': s.get('img', ''), 'nome': s.get('nome', ''), 'testo': s.get('testo', '')} for s in d['stanze']}
open('build/web/js/stanze_dati.js', 'w').write('// Generato da tools/costruisci_web.sh (dati/carte.json)\nexport const STANZE = ' + json.dumps(out, ensure_ascii=False) + ';\n')
PY
cp assets/segnalini/copertina.webp build/web/img/
V=$(date -u +%Y%m%d%H%M)
sed -i "s/__VERSIONE__/$V/g" build/web/index.html build/web/telefono.html
sed -i -E "s#(from '\./[a-z_]+\.js)'#\\1?v=$V'#g" build/web/js/*.js
touch build/web/.nojekyll
echo "Pronto in build/web"
