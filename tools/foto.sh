#!/bin/bash
# Screenshot del gioco: tools/foto.sh <prova> <larghezza>x<altezza> <file.png> [altri parametri]
cd "$(dirname "$0")/.."
P=$1; DIM=$2; F=$(realpath -m $3); shift 3
${GODOT:-godot} --headless --path . --import >/dev/null 2>&1
xvfb-run -a -s "-screen 0 ${DIM}x24" ${GODOT:-godot} --path . --rendering-driver opengl3 --resolution $DIM -- prova=$P foto=$F "$@" 2>&1 | grep -E "ERROR|SCRIPT" | head -20
