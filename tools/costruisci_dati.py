#!/usr/bin/env python3
"""Costruisce dati/carte.json e copia le immagini (in assets/) a partire dall'esportazione del modulo TTS.

Uso: python3 tools/costruisci_dati.py <cartella export>
La cartella export contiene carte/, stanze/, corridoi/, segnalini/, indice_carte.json, uniche.json
(prodotti dagli script di estrazione nella cartella Nemesis della Ludoteca).
"""
import json, os, sys, shutil
from PIL import Image

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
EX = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/src/export'
D = os.path.join(R, 'tools', 'dati')
uniche = json.load(open(os.path.join(EX, 'uniche.json')))

def copie(mazzo, img):
    """tutte le copie (nomi immagine) uguali all'immagine rappresentativa"""
    for v in uniche.get(mazzo, {}).values():
        if img in v:
            return sorted(v)
    return [img]

def leggi(n):
    return json.load(open(os.path.join(D, n), encoding='utf-8'))

out = {}
# eventi: una copia ciascuno
out['eventi'] = leggi('eventi.json')
# attacchi: espandi le copie
att = []
for a in leggi('attacchi.json'):
    base = int(a['img'].split('_')[1])
    for k in range(a.get('n', 1)):
        b = dict(a); b['img'] = 'attacco_%02d' % (base + k); b.pop('n', None); att.append(b)
out['attacchi'] = att
out['supporto'] = leggi('supporto.json')
ogg = []
for o in leggi('oggetti.json'):
    pref = {'G': 'oggetto_a', 'R': 'oggetto_b', 'V': 'oggetto_c'}[o['mazzo']]
    lst = copie(pref, o['img'])
    assert len(lst) == o['n'], (o['id'], lst)
    for im in lst:
        b = dict(o); b['img'] = im; b.pop('n', None); ogg.append(b)
out['oggetti'] = ogg
fer = []
for f in leggi('ferite.json'):
    for im in copie('ferita', f['img']):
        b = dict(f); b['img'] = im; b.pop('n', None); fer.append(b)
out['ferite'] = fer
reg = []
for q in leggi('regina.json'):
    for im in copie('regina', q['img']):
        b = dict(q); b['img'] = im; b.pop('n', None); reg.append(b)
out['regina'] = reg
out['esplorazione'] = leggi('esplorazione.json')
ob = leggi('obiettivi.json')
mis = []
for o in ob['missione']:
    lst = []
    for r in (o.get('imgs') or [o['img']]):
        for im in copie('obiettivo_missione', r):
            if im not in lst:
                lst.append(im)
    for im in lst:
        b = dict(o); b['img'] = im; b.pop('imgs', None); mis.append(b)
out['obiettivi_missione'] = mis
out['obiettivi_privati'] = ob['privato']
cp = leggi('compiti.json')
out['compiti'] = cp['compiti']
out['coop'] = cp['coop']
out['robot'] = leggi('robot.json')
# azioni dei personaggi
az = {}
comuni = {}
for n in ['azioni_1.json', 'azioni_2.json', 'azioni_3.json', 'azioni_4.json']:
    d = leggi(n)
    comuni.update(d.pop('comuni', {}))
    az.update(d)
for p, lst in az.items():
    for c in lst:
        base = comuni.get(c['id'], {})
        for k, v in base.items():
            c.setdefault(k, v)
out['azioni'] = az
# origini dell'Appaltatore (espansione): 5 carte proprie al posto di quelle del Consulente, arma e oggetto propri
co = leggi('contractor.json')
# definizioni già presenti nei mazzi dei personaggi (per le carte con lo stesso id)
noti = {}
for lst in az.values():
    for c in lst:
        if 'nome' in c and c['id'] not in noti:
            noti[c['id']] = {k: v for k, v in c.items() if k in ('nome', 'testo', 'reazione', 'testo_reazione')}
origini = []
for o in co['origini']:
    o = dict(o)
    if o['id'] != 'consultant':
        lst = []
        for k, c in enumerate(o['carte']):
            c = dict(c)
            base = dict(noti.get(c['id'], {}))
            base.update(comuni.get(c['id'], {}))
            base.update(co['comuni'].get(c['id'], {}))
            for kk, v in base.items():
                c.setdefault(kk, v)
            c['img'] = 'contr_%s_%02d' % (o['id'], k)
            lst.append(c)
        o['carte'] = lst
    origini.append(o)
out['origini_appaltatore'] = origini
out['personaggi'] = leggi('personaggi.json')
out['stanze'] = leggi('stanze.json')
out['corridoi'] = leggi('corridoi.json')
out['contaminazione'] = leggi('contaminazione.json')
out['neoflesh'] = leggi('neoflesh.json')
out['xyrian'] = leggi('xyrian.json')
out['sangrevori'] = leggi('sangrevori.json')
json.dump(out, open(os.path.join(R, 'dati', 'carte.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)

# immagini usate
usate = set()
def raccogli(x):
    if isinstance(x, dict):
        for k, v in x.items():
            if k in ('img', 'retro') and isinstance(v, str):
                usate.add(v)
            else:
                raccogli(v)
    elif isinstance(x, list):
        for v in x:
            raccogli(v)
raccogli(out)
for m in ['evento', 'attacco', 'supporto', 'oggetto_a', 'oggetto_b', 'oggetto_c', 'ferita', 'regina', 'contaminazione',
          'esplorazione', 'obiettivo_missione', 'obiettivo_privato', 'compito', 'robot', 'coop']:
    usate.add(m + '_retro')
manca = 0
for n in sorted(usate):
    src = os.path.join(EX, 'carte', n + '.webp')
    dst = os.path.join(R, 'assets', 'carte', n + '.webp')
    if not os.path.exists(src):
        print('manca', n); manca += 1; continue
    if os.path.exists(dst):
        continue
    im = Image.open(src).convert('RGB')
    # armi e oggetti pesanti delle origini: la carta è stampata di traverso
    if n.startswith('contr_') and '_ogg' in n:
        for o in origini:
            for it in (o.get('arma'), o.get('ogg')):
                if it and it['img'] == n and it['tipo'] == 'pesante':
                    im = im.rotate(90, expand=True)
    lato = max(im.size)
    if lato > 760:
        r = 760 / lato
        im = im.resize((round(im.width * r), round(im.height * r)), Image.LANCZOS)
    im.save(dst, quality=82)
print('carte:', len(usate), 'mancanti:', manca)
