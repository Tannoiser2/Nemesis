class_name Mappa
extends RefCounted
## Geometria della Struttura: caselle esagonali (colonne 0..8, righe 0..4, colonna+riga pari),
## direzioni dei corridoi e posizioni sullo schermo. Tutto statico.

const COLONNE := 9
const RIGHE := 5
const DIREZIONI := {"E": Vector2i(2, 0), "W": Vector2i(-2, 0), "NE": Vector2i(1, -1), "NW": Vector2i(-1, -1), "SE": Vector2i(1, 1), "SW": Vector2i(-1, 1)}
const OPPOSTA := {"E": "W", "W": "E", "NE": "SW", "SW": "NE", "NW": "SE", "SE": "NW"}
## orientamento dei corridoi come sulle carte Evento: "-" orizzontale, "/" sale verso destra, "\\" scende verso destra
const ORIENTAMENTO := {"E": "-", "W": "-", "NE": "/", "SW": "/", "NW": "\\", "SE": "\\"}
const IBERNATORIO := "4,0"
const ATTERRAGGIO := "0,2"
## distanza in pixel (mappa logica) fra i centri di due stanze vicine in orizzontale
const PASSO := 300.0

static func chiave(c: int, r: int) -> String:
	return "%d,%d" % [c, r]

static func cr(k: String) -> Vector2i:
	var p = k.split(",")
	return Vector2i(int(p[0]), int(p[1]))

static func valida(c: int, r: int) -> bool:
	return c >= 0 and c < COLONNE and r >= 0 and r < RIGHE and (c + r) % 2 == 0

static func tutte() -> Array:
	var l = []
	for r in RIGHE:
		for c in COLONNE:
			if valida(c, r):
				l.append(chiave(c, r))
	return l

static func vicina(k: String, d: String) -> String:
	var p = cr(k) + DIREZIONI[d]
	if valida(p.x, p.y):
		return chiave(p.x, p.y)
	return ""

static func direzione(da: String, a: String) -> String:
	var dd = cr(a) - cr(da)
	for d in DIREZIONI:
		if DIREZIONI[d] == dd:
			return d
	return ""

static func sezione(k: String) -> String:
	var c = cr(k).x
	if c <= 2:
		return "A"
	if c <= 5:
		return "B"
	return "C"

static func chiave_corr(a: String, b: String) -> String:
	if a < b:
		return a + "|" + b
	return b + "|" + a

static func estremi(kc: String) -> Array:
	return kc.split("|")

## centro di una stanza sulla mappa logica (origine in alto a sinistra)
static func centro(k: String) -> Vector2:
	var p = cr(k)
	return Vector2(PASSO * 0.6 + p.x * PASSO * 0.5, PASSO * 0.55 + p.y * PASSO * 0.866)

static func centro_corr(kc: String) -> Vector2:
	var e = estremi(kc)
	return (centro(e[0]) + centro(e[1])) * 0.5

static func dimensione() -> Vector2:
	return Vector2(PASSO * 0.6 * 2 + (COLONNE - 1) * PASSO * 0.5, PASSO * 0.55 * 2 + (RIGHE - 1) * PASSO * 0.866)

## ordine "dall'alto a sinistra, riga per riga" usato dal regolamento per risolvere gli effetti
static func ordine_lettura(pos: Vector2) -> float:
	return pos.y * 10000.0 + pos.x

const NOME_DIREZIONE := {"E": "a destra", "W": "a sinistra", "NE": "in alto a destra", "NW": "in alto a sinistra", "SE": "in basso a destra", "SW": "in basso a sinistra"}

## "(in alto a destra)": dove si trova a rispetto a da sulla mappa
static func dove(da: String, a: String) -> String:
	var d = direzione(da, a)
	return " (%s)" % NOME_DIREZIONE[d] if NOME_DIREZIONE.has(d) else ""
