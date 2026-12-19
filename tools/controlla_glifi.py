#!/usr/bin/env python3
"""Controlla che ogni carattere dei testi del gioco (script e dati delle carte) esista nei font usati: niente quadratini.
Uso: python3 tools/controlla_glifi.py"""
import glob, os, re, sys, json
from fontTools.ttLib import TTFont
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
testi = []
for f in glob.glob(R + '/scripts/*.gd'):
    src = '\n'.join(l for l in open(f, encoding='utf-8').read().splitlines() if not l.strip().startswith('#'))
    testi += re.findall(r'"((?:[^"\\]|\\.)*)"', src)
def raccogli(x):
    if isinstance(x, dict):
        for v in x.values(): raccogli(v)
    elif isinstance(x, list):
        for v in x: raccogli(v)
    elif isinstance(x, str):
        testi.append(x)
raccogli(json.load(open(R + '/dati/carte.json', encoding='utf-8')))
car = set(''.join(testi)) - set('\n\t\r\\')
errori = 0
for font in ['Exo2.ttf', 'Oxanium.ttf']:
    cmap = TTFont(R + '/assets/font/' + font).getBestCmap()
    manca = sorted(c for c in car if ord(c) not in cmap and ord(c) > 31)
    if manca:
        print(f'{font}: mancano {"".join(manca)!r} ' + ' '.join(f'U+{ord(c):04X}' for c in manca)); errori += 1
    else:
        print(f'{font}: tutti i {len(car)} caratteri ci sono')
sys.exit(1 if errori else 0)
