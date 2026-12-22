class_name VistaMappa
extends Control
## Disegno 2D della Struttura con le tessere originali: stanze, corridoi, porte, segnalini, Intrusi e personaggi.
## Pan, zoom e rotazione con mouse/rotella e con le dita (ToccoMappa).

signal cliccato(cosa: String, chiave: String)

var r = null
var evidenzia = {}          # chiave stanza/corridoio -> true (opzioni cliccabili)
var zoom = 0.6
var offset = Vector2(40, 30)
var angolo = 0.0
var tocco = ToccoMappa.new()
var tex = {}
var font: Font
var font_titoli: Font
var trascina = false
var ultimo = Vector2.ZERO
var tempo := 0.0
# animazioni: le pedine scivolano da un luogo all'altro (attraverso il corridoio)
var anim := {}            # chiave pedina -> {da, via, a, t0, dur}
var ultimo_bers := {}     # chiave -> ultima posizione di arrivo
var ultimo_luogo := {}    # chiave -> ultima stanza/corridoio
var pos_vista := {}       # chiave -> posizione disegnata in questo fotogramma
var effetti: Array = []   # spari, raffiche, ferite... {tipo, t0, dur, dati}

const R_STANZA := Mappa.R_STANZA
const COL_SEZ := {"A": Color(0.25, 0.85, 0.6), "B": Color(0.35, 0.55, 1.0), "C": Color(0.95, 0.3, 0.45)}
const COL_INTRUSO := Color(0.55, 0.9, 0.75)

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	font = load("res://assets/font/Exo2.ttf")
	font_titoli = load("res://assets/font/Oxanium.ttf")
	resized.connect(func():
		if not mossa_utente and size.x > 50 and size.y > 50:
			adatta())

var _adattata := false
var mossa_utente := false   # dopo un pan/zoom a mano la mappa non si reinquadra da sola

var meta_offset = null      # inquadratura automatica in corso (regia)
var meta_zoom := 0.0
var ultimo_tocco := -100.0   # quando l'utente ha mosso la mappa a mano

## porta un luogo (stanza o corridoio) al centro della mappa, con uno zoom leggibile
func vai_a(luogo: String, zoom_min := 0.55) -> void:
	if r == null or luogo == "" or size.x < 50:
		return
	meta_zoom = maxf(zoom, zoom_min)
	meta_offset = size * 0.5 - _centro_luogo(luogo) * meta_zoom

## stanza più vicina al centro della mappa (per il suono del fuoco)
func luogo_al_centro() -> String:
	if r == null:
		return ""
	var q: Vector2 = trasf().affine_inverse() * (size * 0.5)
	var best := ""
	var bd := 1e9
	for k in r.stanze:
		var dd := q.distance_to(Mappa.centro(k))
		if dd < bd:
			bd = dd
			best = k
	return best if bd < 400.0 else ""

func _process(d: float) -> void:
	tempo += d
	if meta_offset != null:
		var f := 1.0 - exp(-d * 4.0)
		offset = offset.lerp(meta_offset, f)
		zoom = lerpf(zoom, meta_zoom, f)
		if offset.distance_to(meta_offset) < 1.0 and absf(zoom - meta_zoom) < 0.002:
			meta_offset = null
		queue_redraw()
	effetti = effetti.filter(func(e): return tempo - e.t0 < e.dur)
	var vivo := not evidenzia.is_empty() or not anim.is_empty() or not effetti.is_empty()
	if r != null and not vivo:
		# fuoco e aria del supporto vitale sono sempre in movimento
		vivo = r.stanze.values().any(func(st): return st.fuoco) or r.supporto.values().any(func(v): return v)
	if vivo:
		queue_redraw()

## posizione animata di una pedina: se il suo luogo cambia, scivola dalla posizione attuale
func _pos(chiave: String, bersaglio: Vector2, luogo: String) -> Vector2:
	if ultimo_bers.has(chiave) and ultimo_bers[chiave].distance_to(bersaglio) > 2.0:
		var da: Vector2 = pos_vista.get(chiave, ultimo_bers[chiave])
		var via: Vector2 = da.lerp(bersaglio, 0.5)
		var l0: String = ultimo_luogo.get(chiave, "")
		var dur := 0.45
		if l0 != luogo and l0 != "" and not l0.contains("|") and not luogo.contains("|"):
			var kc := Mappa.chiave_corr(l0, luogo)
			if r.corridoi.has(kc):
				via = Mappa.centro_tunnel(kc)
				dur = 0.75
		elif l0 != luogo:
			dur = 0.55
		anim[chiave] = {"da": da, "via": via, "a": bersaglio, "t0": tempo, "dur": dur}
	ultimo_bers[chiave] = bersaglio
	ultimo_luogo[chiave] = luogo
	var p := bersaglio
	if anim.has(chiave):
		var an: Dictionary = anim[chiave]
		var u: float = clampf((tempo - an.t0) / an.dur, 0.0, 1.0)
		if u >= 1.0:
			anim.erase(chiave)
		else:
			var e := u * u * (3.0 - 2.0 * u)
			var q0: Vector2 = an.da.lerp(an.via, e)
			var q1: Vector2 = an.via.lerp(an.a, e)
			p = q0.lerp(q1, e)
			# passo: un leggero saltello
			p.y -= absf(sin(u * PI * 4.0)) * 6.0
	pos_vista[chiave] = p
	return p

## evento grafico dal motore (spari, ferite, morti...)
func fx(tipo: String, dati: Dictionary) -> void:
	var dur := {"sparo": 0.7, "raffica": 1.1, "granata": 0.8, "attacco": 0.5, "ferita": 0.8, "morte": 0.9, "comparsa": 1.6, "regina": 0.9, "morte_pg": 1.2, "rumore": 2.4, "segnale": 1.6}.get(tipo, 0.0)
	if dur <= 0.0:
		return
	var e := {"tipo": tipo, "t0": tempo, "dur": dur, "dati": dati.duplicate(), "seme": randi()}
	# posizioni fissate al momento dello sparo (l'Intruso può sparire subito dopo)
	if dati.has("pg"):
		e.dati["p_pg"] = pos_vista.get("pg%d" % dati.pg, Mappa.centro(dati.get("dove", "0,2")) if r != null and r.stanze.has(dati.get("dove", "")) else Vector2.ZERO)
	if dati.has("bersaglio"):
		e.dati["p_x"] = pos_vista.get("x%d" % dati.bersaglio, e.dati.get("p_pg", Vector2.ZERO) + Vector2(0, -70))
	if dati.has("id"):
		e.dati["p_x"] = pos_vista.get("x%d" % dati.id, _centro_luogo(dati.get("dove", "")))
	if dati.has("corr"):
		e.dati["p_c"] = Mappa.centro_tunnel(dati.corr)
	effetti.append(e)
	queue_redraw()

func _centro_luogo(l: String) -> Vector2:
	if l == "":
		return Vector2.ZERO
	return Mappa.centro_tunnel(l) if l.contains("|") else Mappa.centro(l)

func t(path: String) -> Texture2D:
	if path == "":
		return null
	if not tex.has(path):
		tex[path] = Testi.carica_tradotta(path)
	return tex[path]

func trasf() -> Transform2D:
	var c = size * 0.5
	var m = Transform2D.IDENTITY
	m = m.translated(-c).rotated(angolo).translated(c)
	return m * Transform2D(0.0, Vector2(zoom, zoom), 0.0, offset)

func adatta() -> void:
	# inquadra le stanze scoperte e le caselle vicine (tutta la Struttura all'inizio è troppo piccola)
	var rect := Rect2()
	var primo := true
	var dove: Array = []
	if r != null:
		for s in r.stanze:
			dove.append(s)
			for d in ["NE", "E", "SE", "SW", "W", "NW"]:
				var v = Mappa.vicina(s, d)
				if v != "" and r.corridoi.has(Mappa.chiave_corr(s, v)):
					dove.append(v)
	if dove.is_empty():
		var dim: Vector2 = Mappa.dimensione()
		rect = Rect2(Vector2.ZERO, dim)
	else:
		for s in dove:
			var c: Vector2 = Mappa.centro(s)
			var rr: float = Mappa.raggio(s) * 1.1
			var q := Rect2(c - Vector2(rr, rr), Vector2(rr, rr) * 2)
			rect = q if primo else rect.merge(q)
			primo = false
	rect = rect.grow(60)
	zoom = minf(size.x / rect.size.x, size.y / rect.size.y)
	zoom = clampf(zoom, 0.15, 1.15)
	offset = size * 0.5 - rect.get_center() * zoom
	angolo = 0.0
	_adattata = size.x > 50
	mossa_utente = false
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.05, 0.06))
	if r == null:
		return
	draw_set_transform_matrix(trasf())
	_disegna_griglia()
	for k in r.corridoi:
		_disegna_corridoio(k)
	for s in r.stanze:
		_disegna_stanza(s)
	_disegna_aria()
	for s in r.stanze:
		if r.stanze[s].fuoco:
			_disegna_fiamme(s)
	for k in r.corridoi:
		_disegna_contenuto_corridoio(k)
	for s in r.stanze:
		_disegna_contenuto_stanza(s)
	_disegna_effetti()
	_disegna_evidenze()
	draw_set_transform_matrix(Transform2D.IDENTITY)

func hex_punti(c: Vector2, rr: float) -> PackedVector2Array:
	var p = PackedVector2Array()
	for k in 6:
		var a = deg_to_rad(90.0 + 60.0 * k)
		p.append(c + Vector2(cos(a), sin(a)) * rr)
	return p

func _disegna_griglia() -> void:
	for s in Mappa.tutte():
		if r.stanze.has(s):
			continue
		var c = Mappa.centro(s)
		var col: Color = COL_SEZ[Mappa.sezione(s)]
		col.a = 0.18
		var pts = hex_punti(c, Mappa.raggio(s) * 0.95)
		pts.append(pts[0])
		draw_polyline(pts, col, 3.0, true)

func _disegna_corridoio(k: String) -> void:
	var c: Dictionary = r.corridoi[k]
	var tr = Mappa.tratto_corr(k)
	var a: Vector2 = tr[0]
	var b: Vector2 = tr[1]
	var ang = (b - a).angle()
	var lung = a.distance_to(b)
	var m = (a + b) * 0.5
	var tx: Texture2D = t("res://assets/corridoi/rinforzato.webp" if c.rinf else ("res://assets/corridoi/%s.webp" % c.img if c.img != "" else ""))
	# la tessera ha il corridoio in orizzontale: copre il tratto fra le due stanze, con le punte di lato
	draw_set_transform_matrix(trasf() * Transform2D(ang, m))
	var alto = lung * Mappa.ASPETTO_CORR
	if tx:
		draw_texture_rect(tx, Rect2(-lung * 0.5, -alto * 0.5, lung, alto), false)
	else:
		draw_rect(Rect2(-lung * 0.5, -alto * 0.3, lung, alto * 0.6), Color(0.12, 0.16, 0.18))
	draw_set_transform_matrix(trasf())
	# valore di Rumore (il corridoio rinforzato vale 0)
	if c.rinf:
		_targhetta(m, "0", Color(0.98, 0.82, 0.15), Color(0.05, 0.05, 0.05))

func _targhetta(p: Vector2, txt: String, fondo: Color, testo: Color, rr := 18.0) -> void:
	draw_circle(p, rr, fondo)
	draw_arc(p, rr, 0, TAU, 24, Color(0, 0, 0, 0.6), 2.0)
	var sz = font_titoli.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 24)
	draw_string(font_titoli, p + Vector2(-sz.x * 0.5, 9), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, testo)

func _disegna_stanza(s: String) -> void:
	var c = Mappa.centro(s)
	var st: Dictionary = r.stanze[s]
	var def: Dictionary = r.def_stanza(st.def)
	var col: Color = COL_SEZ[Mappa.sezione(s)]
	var rr = Mappa.raggio(s)
	var pts = hex_punti(c, rr)
	if st.def == "hibernatorium" and not r.hib_scoperto:
		draw_colored_polygon(pts, Color(0.06, 0.1, 0.16))
		var p2 = pts.duplicate()
		p2.append(pts[0])
		draw_polyline(p2, col, 4.0, true)
		_testo_centrato(c + Vector2(0, -10), "IBERNATORIO", 26, Color(0.7, 0.85, 1.0))
		_testo_centrato(c + Vector2(0, 24), "non scoperto", 20, Color(0.6, 0.7, 0.8))
		return
	var tx: Texture2D = t("res://assets/stanze/%s.webp" % def.get("img", "")) if def.get("img", "") != "" else null
	if tx:
		draw_texture_rect(tx, Rect2(c - Vector2(R_STANZA, R_STANZA) * 1.02, Vector2(R_STANZA, R_STANZA) * 2.04), false)
	else:
		draw_colored_polygon(pts, Color(0.08, 0.13, 0.2))
		_testo_centrato(c + Vector2(0, -40), def.nome.to_upper(), 24, Color(0.75, 0.9, 1.0))
		_testo_centrato(c + Vector2(0, -8), "Tira per il Rumore e ibernati", 17, Color(0.7, 0.8, 0.9))
		_testo_centrato(c + Vector2(0, 18), "ATTIVO" if r.hib_attivo else "SPENTO", 22, Color(0.4, 1, 0.6) if r.hib_attivo else Color(1, 0.4, 0.4))
	var p2 = pts.duplicate()
	p2.append(pts[0])
	draw_polyline(p2, col.darkened(0.2), 3.0, true)

func _testo_centrato(p: Vector2, txt: String, dim: int, col: Color, f: Font = null) -> void:
	var ff = f if f else font_titoli
	var sz = ff.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, dim)
	draw_string_outline(ff, p + Vector2(-sz.x * 0.5, dim * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, 6, Color(0, 0, 0, 0.85))
	draw_string(ff, p + Vector2(-sz.x * 0.5, dim * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, col)

func _disegna_contenuto_corridoio(k: String) -> void:
	var c: Dictionary = r.corridoi[k]
	var e = Mappa.estremi(k)
	var a = Mappa.centro(e[0])
	var b = Mappa.centro(e[1])
	var m = Mappa.centro_tunnel(k)
	var dirv = (b - a).normalized()
	# porta
	if c.porta_slot:
		var lato: String = c.porta_lato
		var pp: Vector2 = Mappa.centro(lato) + (m - Mappa.centro(lato)).normalized() * (Mappa.raggio(lato) * 0.88)
		var col = Color(0.4, 0.8, 1.0)
		if c.porta == "chiusa":
			col = Color(1.0, 0.55, 0.15)
		elif c.porta == "distrutta":
			col = Color(0.45, 0.45, 0.45)
		var nrm = dirv.orthogonal() * 40.0
		draw_line(pp - nrm, pp + nrm, Color(0, 0, 0), 16.0)
		draw_line(pp - nrm, pp + nrm, col, 10.0 if c.porta == "chiusa" else 4.0)
	# segnalino Rumore
	if c.seg and int(c.get("ombre", 0)) > 0:
		var no: int = c.ombre
		for j in no:
			_icona_ombra(m + dirv.orthogonal() * 62.0 + dirv * (float(j) - float(no - 1) * 0.5) * 40.0)
	elif c.seg:
		var q = m + dirv.orthogonal() * 62.0
		_icona_rumore(q)
	# intrusi
	var lst: Array = r.intrusi_corr(k)
	for j in lst.size():
		var x: Dictionary = lst[j]
		var off = dirv * ((j - (lst.size() - 1) * 0.5) * 46.0) - dirv.orthogonal() * 6.0
		_disegna_intruso(_pos("x%d" % x.id, m + off, k), x, 0.7)

## Sangrevores: un'Ombra (goccia scura dal bordo rosso)
func _icona_ombra(q: Vector2) -> void:
	var tri = PackedVector2Array([q + Vector2(0, -22), q + Vector2(17, 6), q + Vector2(0, 20), q + Vector2(-17, 6)])
	draw_colored_polygon(tri, Color(0.1, 0.0, 0.03, 0.95))
	var bordo = tri.duplicate()
	bordo.append(tri[0])
	draw_polyline(bordo, Color(0.85, 0.1, 0.15), 3.0, true)
	draw_circle(q + Vector2(0, 2), 4.5, Color(0.85, 0.1, 0.15))

func _icona_rumore(q: Vector2) -> void:
	var tri = PackedVector2Array([q + Vector2(0, -24), q + Vector2(22, 16), q + Vector2(-22, 16)])
	draw_colored_polygon(tri, Color(0.98, 0.8, 0.12))
	var t2 = tri.duplicate()
	t2.append(tri[0])
	draw_polyline(t2, Color(0.1, 0.08, 0), 3.0, true)
	for k in 3:
		draw_arc(q + Vector2(0, 8), 5.0 + k * 5.0, deg_to_rad(200), deg_to_rad(340), 8, Color(0.1, 0.08, 0), 2.0)

const FIG_NEO := {"A": "larvae", "B": "slasher", "C": "ironclad", "D": "firespitter", "E": "crawlmine", "X": "breeder", "Q": "queen"}

func _disegna_intruso(p: Vector2, x: Dictionary, sc := 0.8) -> void:
	if x.get("tipo", "") == "Y":
		var ty: Texture2D = t("res://assets/segnalini/xyr_fig_%d.webp" % (x.id % 3))
		var dy: float = 100.0 * sc / 0.8
		draw_circle(p + Vector2(0, dy * 0.1), dy * 0.44, Color(0, 0, 0, 0.6))
		draw_circle(p, dy * 0.42, Color(0.04, 0.12, 0.25, 0.85))
		draw_arc(p, dy * 0.42, 0, TAU, 32, Color(0.95, 0.3, 0.3) if x.get("ferito", false) else Color(0.35, 0.75, 1.0), 3.5)
		if ty:
			var tsy = ty.get_size()
			var ry = tsy * (dy / maxf(tsy.x, tsy.y))
			draw_texture_rect(ty, Rect2(p - ry * 0.5, ry), false)
		if x.colpi > 0:
			_targhetta(p + Vector2(dy * 0.38, -dy * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)
		return
	if x.has("tipo"):
		var txn: Texture2D = t("res://assets/segnalini/neo_fig_%s.webp" % FIG_NEO.get(x.tipo, "slasher"))
		var dn: float = {"A": 62.0, "X": 80.0, "Q": 130.0}.get(x.tipo, 88.0) * sc / 0.8
		draw_circle(p + Vector2(0, dn * 0.1), dn * 0.44, Color(0, 0, 0, 0.6))
		draw_circle(p, dn * 0.42, Color(0.32, 0.08, 0.06, 0.85))
		draw_arc(p, dn * 0.42, 0, TAU, 32, Color(0.95, 0.45, 0.2) if x.tipo != "X" else Color(0.85, 0.75, 0.4), 3.0)
		if txn:
			var tsn = txn.get_size()
			var rn = tsn * (dn / maxf(tsn.x, tsn.y))
			draw_texture_rect(txn, Rect2(p - rn * 0.5, rn), false)
		if x.colpi > 0:
			_targhetta(p + Vector2(dn * 0.38, -dn * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)
		return
	var nomi = {"larva": "fig_larva", "adulto": "fig_adulto", "drone": "fig_drone", "regina": "fig_regina"}
	var nome_fig: String = nomi[x.t]
	if r.sang():
		nome_fig = "sang_" + nome_fig + ("2" if x.t == "adulto" and x.id % 2 == 1 else "")
	var tx: Texture2D = t("res://assets/segnalini/%s.webp" % nome_fig)
	var dim = {"larva": 60.0, "adulto": 86.0, "drone": 100.0, "regina": 130.0}[x.t] * sc / 0.8
	draw_circle(p + Vector2(0, dim * 0.08), dim * 0.42, Color(0, 0, 0, 0.55))
	if tx:
		var ts = tx.get_size()
		var rr = ts * (dim / maxf(ts.x, ts.y))
		draw_texture_rect(tx, Rect2(p - rr * 0.5, rr), false)
	if x.colpi > 0:
		_targhetta(p + Vector2(dim * 0.38, -dim * 0.38), str(x.colpi), Color(0.85, 0.1, 0.1), Color(1, 1, 1), 14.0)

func _disegna_contenuto_stanza(s: String) -> void:
	var c = Mappa.centro(s)
	var st: Dictionary = r.stanze[s]
	# segnalini di stato a sinistra
	var y = -60.0
	if st.fuoco:
		y += 0
	if st.guasto:
		_icona_guasto(c + Vector2(-R_STANZA * 0.62, y))
		y += 48
	for k in st.sic:
		_icona_scudo(c + Vector2(R_STANZA * 0.62, -60 + k * 42))
	if st.def == "nest":
		for k in r.uova:
			var tx: Texture2D = t("res://assets/segnalini/uovo.webp")
			if tx:
				draw_texture_rect(tx, Rect2(c + Vector2(-70 + k * 30, 40), Vector2(36, 36)), false)
	# Xyrian: Tracce, Oggetti lasciati, segnalino Alleanza
	if r.xyr:
		var xs: Array = []
		if s in r.tracce:
			xs.append("xyr_traccia")
		for k in r.xyr_oggetti.get(s, 0):
			xs.append("xyr_oggetto_tok")
		if r.alleanza_stanza == s:
			xs.append("xyr_alleanza_tok")
		for k in xs.size():
			var tx2: Texture2D = t("res://assets/segnalini/%s.webp" % xs[k])
			if tx2:
				draw_texture_rect(tx2, Rect2(c + Vector2(-R_STANZA * 0.25 + k * 48.0, R_STANZA * 0.5) - Vector2(22, 22), Vector2(44, 44)), false)
	# UAV dell'Operatrice
	if not r.uav.is_empty() and r.uav.get("pos", "") == s:
		_icona_uav(c + Vector2(-R_STANZA * 0.5, R_STANZA * 0.45))
	# robot
	if r.robot.rivelato and r.robot.pos == s:
		_icona_robot(c + Vector2(R_STANZA * 0.55, R_STANZA * 0.45))
	# personaggi
	var pres: Array = []
	for p in r.pg:
		if p.stato == "attivo" and p.pos == s:
			pres.append(p)
		elif p.stato == "morto" and p.get("corpo", "") == s and r.modo == "coop":
			pres.append(p)
	for j in pres.size():
		var p: Dictionary = pres[j]
		var pos = c + Vector2((j - (pres.size() - 1) * 0.5) * 70.0, 30.0)
		_disegna_pg(_pos("pg%d" % p.i, pos, s), p)
	# intrusi
	var lst: Array = r.intrusi_in(s)
	for j in lst.size():
		var pos = c + Vector2((j - (lst.size() - 1) * 0.5) * 62.0, -40.0)
		_disegna_intruso(_pos("x%d" % lst[j].id, pos, s), lst[j], 0.8)

func _disegna_pg(pos: Vector2, p: Dictionary) -> void:
	var col = Color(p.colore)
	var morto: bool = p.stato == "morto"
	draw_circle(pos, 34, Color(0, 0, 0, 0.7))
	var tx: Texture2D = t("res://assets/segnalini/ritratto_%s.webp" % p.get("volto", p.id))
	if tx:
		var ts = tx.get_size()
		var lato = minf(ts.x, ts.y)
		var src = Rect2((ts.x - lato) * 0.5, 0, lato, lato)
		draw_texture_rect_region(tx, Rect2(pos - Vector2(30, 30), Vector2(60, 60)), src, Color(0.45, 0.45, 0.45) if morto else Color.WHITE)
	draw_arc(pos, 32, 0, TAU, 32, col, 6.0, true)
	if r.corrente == p.i:
		draw_arc(pos, 40 + sin(tempo * 5.0) * 3.0, 0, TAU, 32, Color(1, 1, 1, 0.9), 3.0, true)
	if morto:
		draw_line(pos + Vector2(-26, -26), pos + Vector2(26, 26), Color(0.9, 0.1, 0.1), 6)
		draw_line(pos + Vector2(26, -26), pos + Vector2(-26, 26), Color(0.9, 0.1, 0.1), 6)

func _icona_fuoco(p: Vector2) -> void:
	var pts = PackedVector2Array()
	for k in 24:
		var a = TAU * k / 24.0
		var rr = 18.0 + (8.0 if k % 4 == 0 else 0.0)
		pts.append(p + Vector2(sin(a), -cos(a)) * rr * Vector2(0.8, 1.1))
	draw_colored_polygon(pts, Color(1.0, 0.45, 0.05))
	draw_circle(p + Vector2(0, 6), 9, Color(1, 0.85, 0.2))

func _icona_guasto(p: Vector2) -> void:
	for k in 8:
		var a = TAU * k / 8.0
		draw_line(p, p + Vector2(cos(a), sin(a)) * 22, Color(0.75, 0.75, 0.78), 9)
	draw_circle(p, 15, Color(0.7, 0.7, 0.73))
	draw_circle(p, 7, Color(0.15, 0.15, 0.17))

func _icona_scudo(p: Vector2) -> void:
	var pts = PackedVector2Array([p + Vector2(-17, -18), p + Vector2(17, -18), p + Vector2(17, 2), p + Vector2(0, 20), p + Vector2(-17, 2)])
	draw_colored_polygon(pts, Color(0.85, 0.92, 1.0))
	var p2 = pts.duplicate()
	p2.append(pts[0])
	draw_polyline(p2, Color(0.1, 0.3, 0.6), 3.0, true)

func _icona_uav(p: Vector2) -> void:
	var col = Color(0.85, 0.78, 0.25)
	for d in [Vector2(-16, -12), Vector2(16, -12), Vector2(-16, 12), Vector2(16, 12)]:
		draw_line(p, p + d, Color(0.15, 0.15, 0.15), 5)
		draw_arc(p + d, 9, 0, TAU, 16, col, 3.0, true)
	draw_circle(p, 9, Color(0.2, 0.22, 0.25))
	draw_circle(p, 4, Color(1.0, 0.35, 0.2))

func _icona_robot(p: Vector2) -> void:
	draw_rect(Rect2(p - Vector2(22, 14), Vector2(44, 26)), Color(0.9, 0.9, 0.95))
	draw_circle(p + Vector2(-9, 0), 5, Color(0.1, 0.2, 0.3))
	draw_circle(p + Vector2(9, 0), 5, Color(0.1, 0.2, 0.3))
	draw_line(p + Vector2(0, -14), p + Vector2(0, -24), Color(0.9, 0.9, 0.95), 4)
	if r.robot.guasto:
		_icona_guasto(p + Vector2(22, -18))

func _disegna_evidenze() -> void:
	var a = 0.55 + 0.35 * sin(tempo * 4.0)
	for k in evidenzia:
		if r.stanze.has(k) or Mappa.cr(k) != Vector2i.ZERO and not k.contains("|"):
			if k.contains("|"):
				continue
			var pts = hex_punti(Mappa.centro(k), Mappa.raggio(k) * 1.04)
			pts.append(pts[0])
			draw_polyline(pts, Color(1, 0.95, 0.3, a), 10.0, true)
		if k.contains("|"):
			var e = Mappa.estremi(k)
			var p0 = Mappa.centro(e[0])
			var p1 = Mappa.centro(e[1])
			var m = Mappa.centro_tunnel(k)
			var dirv = (p1 - p0).normalized()
			draw_line(m - dirv * 60, m + dirv * 60, Color(1, 0.95, 0.3, a), 18.0)

# ---------------------------------------------------------------------
#  Input
# ---------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	var g = tocco.evento(e)
	if not g.is_empty():
		if g.dita >= 2 or g.sposta != Vector2.ZERO:
			_adattata = true
			mossa_utente = true
			meta_offset = null
			ultimo_tocco = tempo
			offset += _ruota_inv(g.sposta)
			if g.zoom != 1.0:
				_zoom_su(g.centro, g.zoom)
			if g.ruota != 0.0:
				angolo += g.ruota
			queue_redraw()
		if g.clic:
			_clic(g.centro)
		accept_event()
		return
	if ToccoMappa.mouse_finto(e):
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom_su(e.position, 1.1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom_su(e.position, 1.0 / 1.1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				trascina = true
				ultimo = e.position
				_premuto = e.position
			else:
				trascina = false
				if e.position.distance_to(_premuto) < 8:
					_clic(e.position)
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			adatta()
		accept_event()
	elif e is InputEventMouseMotion and trascina:
		mossa_utente = true
		meta_offset = null
		ultimo_tocco = tempo
		offset += _ruota_inv(e.position - ultimo)
		ultimo = e.position
		queue_redraw()
		accept_event()

var _premuto = Vector2.ZERO

func _ruota_inv(v: Vector2) -> Vector2:
	return v.rotated(-angolo)

func _zoom_su(p: Vector2, f: float) -> void:
	_adattata = true
	mossa_utente = true
	meta_offset = null
	ultimo_tocco = tempo
	var prima = trasf().affine_inverse() * p
	zoom = clampf(zoom * f, 0.2, 3.0)
	var dopo = trasf().affine_inverse() * p
	offset += (dopo - prima) * zoom
	queue_redraw()

func _clic(p: Vector2) -> void:
	var q = trasf().affine_inverse() * p
	# prima i corridoi (più piccoli), poi le stanze
	var best = ""
	var bd = 1e9
	for k in r.corridoi:
		var d = q.distance_to(Mappa.centro_tunnel(k))
		if d < 90 and d < bd:
			bd = d
			best = k
	if best != "":
		cliccato.emit("corr", best)
		return
	for s in Mappa.tutte():
		if q.distance_to(Mappa.centro(s)) < Mappa.raggio(s):
			cliccato.emit("stanza", s)
			return


# ------------------------------------------------------------------ fuoco, aria, effetti

func _rumore(x: float) -> float:
	return sin(x) * 0.5 + sin(x * 2.3 + 1.7) * 0.3 + sin(x * 5.1 + 0.4) * 0.2

## fiamme vive tutt'intorno, a ridosso delle pareti: lingue che salgono verso il centro, bagliore, fumo e scintille
func _disegna_fiamme(s: String) -> void:
	var c: Vector2 = Mappa.centro(s)
	var rr: float = Mappa.raggio(s)
	var seme: float = float(hash(s) % 1000)
	var v := hex_punti(c, rr * 0.9)
	# bagliore caldo lungo le pareti
	for k in 6:
		draw_circle(c, rr * (0.98 - k * 0.06), Color(1.0, 0.35, 0.04, 0.035))
	draw_circle(c, rr * 0.5, Color(0.0, 0.0, 0.0, 0.0))
	# banda di brace continua lungo le pareti
	for lato in 6:
		var a: Vector2 = v[lato]
		var b: Vector2 = v[(lato + 1) % 6]
		for q in 9:
			var pb := a.lerp(b, (q + 0.5) / 9.0)
			var fl := 0.75 + 0.25 * _rumore(tempo * 7.0 + q * 1.3 + lato * 4.1 + seme)
			draw_circle(pb, rr * 0.1 * fl, Color(1.0, 0.35, 0.02, 0.35))
			draw_circle(pb, rr * 0.055 * fl, Color(1.0, 0.75, 0.25, 0.45))
	var j := 0
	for lato in 6:
		var a: Vector2 = v[lato]
		var b: Vector2 = v[(lato + 1) % 6]
		for q in 8:
			var t := (q + 0.5 + 0.35 * _rumore(seme + j * 5.3)) / 8.0
			var pb := a.lerp(b, clampf(t, 0.0, 1.0))
			var dirv := (c - pb).normalized().rotated(_rumore(seme + j * 2.9) * 0.35)
			var fl := absf(_rumore(tempo * 6.0 + seme + j * 1.7)) + 0.5 * absf(_rumore(tempo * 11.0 + j))
			var h := rr * (0.14 + 0.28 * fl * (0.6 + 0.4 * absf(_rumore(seme + j * 0.77))))
			var wl := rr * (0.05 + 0.04 * absf(_rumore(seme + j * 1.11)))
			var sway := _rumore(tempo * 4.2 + j * 2.3 + seme) * rr * 0.09
			_lingua(pb, dirv, wl * 1.3, h, sway, Color(0.8, 0.12, 0.0, 0.5), Color(0.9, 0.2, 0.0, 0.0))
			_lingua(pb + dirv * 2.0, dirv, wl * 0.85, h * 0.75, sway * 0.85, Color(1.0, 0.5, 0.05, 0.75), Color(1.0, 0.6, 0.1, 0.0))
			_lingua(pb + dirv * 3.0, dirv, wl * 0.45, h * 0.45, sway * 0.6, Color(1.0, 0.95, 0.65, 0.85), Color(1.0, 0.9, 0.5, 0.05))
			j += 1
	# scintille che volano verso il centro
	for k in 24:
		var u := fmod(tempo * (0.45 + 0.06 * (k % 5)) + k * 0.113 + seme * 0.01, 1.0)
		var ang := TAU * fmod(k * 0.618 + seme * 0.01, 1.0)
		var p0 := c + Vector2(cos(ang), sin(ang)) * rr * (0.85 - 0.55 * u)
		draw_circle(p0 + Vector2(0, -u * 30.0), 2.8 * (1.0 - u) + 0.7, Color(1.0, 0.75 - 0.4 * u, 0.25, 0.95 * (1.0 - u)))
	# fumo al centro della stanza
	for k in 5:
		var u := fmod(tempo * 0.15 + k * 0.2 + seme * 0.003, 1.0)
		var pf := c + Vector2(sin(tempo * 0.7 + k * 1.3) * rr * 0.3, rr * 0.2 - u * rr * 0.7)
		draw_circle(pf, rr * (0.18 + u * 0.25), Color(0.1, 0.09, 0.08, 0.22 * (1.0 - u) * minf(1.0, u * 4.0)))

## lingua di fuoco che parte da b e sale nella direzione dirv
func _lingua(b: Vector2, dirv: Vector2, w: float, h: float, sway: float, col_base: Color, col_punta: Color) -> void:
	var nr := dirv.orthogonal()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var n := 10
	var prof := func(t: float) -> float:
		return w * pow(1.0 - t, 0.9) * (0.55 + 0.45 * sin(t * PI * 0.85 + 0.35))
	for k in n + 1:
		var t := float(k) / n
		pts.append(b + nr * (-prof.call(t) + sway * t * t) + dirv * h * t)
		cols.append(col_base.lerp(col_punta, t))
	for k in range(n - 1, 0, -1):
		var t := float(k) / n
		pts.append(b + nr * (prof.call(t) + sway * t * t) + dirv * h * t)
		cols.append(col_base.lerp(col_punta, t))
	draw_polygon(pts, cols)

## aria che circola nelle Sezioni con il Supporto vitale attivo: pulviscolo azzurro portato dal vento
func _disegna_aria() -> void:
	if r.supporto_rimosso:
		return
	for k in r.corridoi:
		var e = Mappa.estremi(k)
		var ok := false
		for x in e:
			if r.stanze.has(x) and r.supporto_attivo(Mappa.sezione(x)):
				ok = true
		if not ok:
			continue
		var a: Vector2 = Mappa.centro(e[0])
		var b: Vector2 = Mappa.centro(e[1])
		var dist := a.distance_to(b)
		var dv := (b - a) / dist
		var nr := dv.orthogonal()
		var ta: float = Mappa.raggio(e[0]) * 0.8 / dist
		var tb: float = 1.0 - Mappa.raggio(e[1]) * 0.8 / dist
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(k)
		for j in 26:
			var vel := rng.randf_range(0.12, 0.3)
			var u := fmod(tempo * vel + rng.randf(), 1.0)
			var lat := rng.randf_range(-26.0, 26.0) + sin(tempo * rng.randf_range(1.5, 3.5) + j) * 6.0
			var p0 := a.lerp(b, ta + (tb - ta) * u) + nr * lat
			_granello(p0, dv * (5.0 + 30.0 * vel), sin(u * PI), rng.randf_range(2.0, 3.4))
	for s in r.stanze:
		if not r.supporto_attivo(Mappa.sezione(s)):
			continue
		var c: Vector2 = Mappa.centro(s)
		var rr: float = Mappa.raggio(s)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(s)
		# vortice leggero: granelli che girano piano attorno al centro
		for j in 34:
			var raggio := rr * rng.randf_range(0.15, 0.85)
			var vel := rng.randf_range(0.25, 0.75)
			var ang := tempo * vel + rng.randf() * TAU
			raggio *= 1.0 + 0.1 * sin(tempo * rng.randf_range(0.5, 1.5) + j)
			var p0 := c + Vector2.from_angle(ang) * raggio
			var tang := Vector2.from_angle(ang + PI * 0.5)
			_granello(p0, tang * (4.0 + 14.0 * vel), 0.55 + 0.45 * sin(tempo * rng.randf_range(0.8, 2.0) + j), rng.randf_range(2.0, 3.4))

## un granello d'aria: puntino chiaro con una codina corta e sottile nella direzione del vento
func _granello(p0: Vector2, scia: Vector2, al: float, gr: float) -> void:
	if al <= 0.02:
		return
	draw_line(p0 - scia, p0, Color(0.45, 0.88, 1.0, 0.4 * al), gr * 0.8, true)
	draw_circle(p0, gr, Color(0.75, 0.97, 1.0, 0.95 * al))

func _disegna_effetti() -> void:
	for e in effetti:
		var u: float = clampf((tempo - e.t0) / e.dur, 0.0, 1.0)
		var d: Dictionary = e.dati
		var rng := RandomNumberGenerator.new()
		rng.seed = e.seme
		match e.tipo:
			"sparo":
				var a: Vector2 = d.get("p_pg", Vector2.ZERO)
				var b: Vector2 = d.get("p_x", a)
				_tracciante(a, b, u, 1.0)
				_scintille(b, u, rng, Color(1.0, 0.85, 0.4), 8)
			"raffica":
				var a: Vector2 = d.get("p_pg", Vector2.ZERO)
				var b: Vector2 = d.get("p_c", a)
				for k in 5:
					var uk := clampf((u - k * 0.1) / 0.55, 0.0, 1.0)
					if uk > 0.0 and uk < 1.0:
						var off := Vector2(rng.randf_range(-22, 22), rng.randf_range(-22, 22))
						_tracciante(a, b + off, uk, 0.8)
						_scintille(b + off, uk, rng, Color(1.0, 0.8, 0.35), 5)
			"granata":
				var c: Vector2 = d.get("p_c", Vector2.ZERO)
				var rr := 20.0 + 120.0 * sqrt(u)
				draw_circle(c, rr, Color(1.0, 0.55, 0.15, 0.55 * (1.0 - u)))
				draw_circle(c, rr * 0.6, Color(1.0, 0.9, 0.5, 0.7 * (1.0 - u)))
				draw_arc(c, rr * 1.15, 0, TAU, 40, Color(0.3, 0.28, 0.25, 0.6 * (1.0 - u)), 10.0)
				_scintille(c, u, rng, Color(1.0, 0.7, 0.3), 16)
			"attacco":
				var c: Vector2 = d.get("p_pg", Vector2.ZERO)
				# tre graffi d'artiglio
				for k in 3:
					var uk := clampf(u * 2.2 - k * 0.25, 0.0, 1.0)
					var a0 := c + Vector2(-34 + k * 18, -36)
					var b0 := c + Vector2(-10 + k * 18, 36)
					var m := a0.lerp(b0, uk)
					draw_line(a0, m, Color(0.85, 0.05, 0.05, 1.0 - u), 6.0, true)
					draw_line(a0, m, Color(1.0, 0.7, 0.7, 0.8 * (1.0 - u)), 2.0, true)
			"ferita":
				var c: Vector2 = d.get("p_pg", Vector2.ZERO)
				draw_arc(c, 36.0 + 30.0 * u, 0, TAU, 32, Color(1.0, 0.1, 0.1, 0.8 * (1.0 - u)), 6.0, true)
				for k in 10 + 4 * int(d.get("n", 1)):
					var ang := rng.randf() * TAU
					var vel := rng.randf_range(50, 120)
					var p := c + Vector2(cos(ang), sin(ang)) * vel * sqrt(u) + Vector2(0, 40.0 * u * u)
					draw_circle(p, rng.randf_range(2.5, 6.0) * (1.0 - u * 0.5), Color(0.6, 0.0, 0.02, 0.9 * (1.0 - u)))
			"morte":
				var c: Vector2 = d.get("p_x", Vector2.ZERO)
				for k in 14:
					var ang := rng.randf() * TAU
					var vel := rng.randf_range(40, 110)
					var p := c + Vector2(cos(ang), sin(ang)) * vel * sqrt(u)
					draw_circle(p, rng.randf_range(3.0, 7.0), Color(0.45, 0.95, 0.3, 0.85 * (1.0 - u)))
				draw_circle(c, 30.0 * (1.0 - u), Color(0.8, 1.0, 0.6, 0.5 * (1.0 - u)))
			"comparsa", "regina":
				var c: Vector2 = d.get("p_x", _centro_luogo(d.get("dove", "")))
				var colc := Color(0.4, 1.0, 0.55) if e.tipo == "comparsa" else Color(0.85, 0.4, 1.0)
				for k in 3:
					var uk := clampf(u - k * 0.15, 0.0, 1.0)
					draw_arc(c, 20.0 + 90.0 * uk, 0, TAU, 36, Color(colc.r, colc.g, colc.b, 0.6 * (1.0 - uk)), 4.0, true)
			"morte_pg":
				var c: Vector2 = d.get("p_pg", Vector2.ZERO)
				draw_circle(c, 60.0 * u + 20.0, Color(0.5, 0.0, 0.0, 0.5 * (1.0 - u)))
			"rumore":
				_effetto_rumore(d, u)
			"segnale":
				var c: Vector2 = Mappa.centro_tunnel(d.corr)
				var al := 1.0 - u
				for k in 2:
					var uk := clampf(u * 1.4 - k * 0.3, 0.0, 1.0)
					draw_arc(c, 30.0 + 70.0 * uk, 0, TAU, 32, Color(1.0, 0.85, 0.2, 0.8 * (1.0 - uk)), 6.0, true)
				_scritta(c + Vector2(0, -62), "RUMORE", 30, Color(1.0, 0.86, 0.3, al))

## tiro del dado Rumore: il risultato in grande sul personaggio e i corridoi che risponde
func _effetto_rumore(d: Dictionary, u: float) -> void:
	var c: Vector2 = d.get("p_pg", Mappa.centro(d.dove) if r.stanze.has(d.dove) else Vector2.ZERO)
	var pericolo: bool = d.v is String
	var entra := clampf(u / 0.12, 0.0, 1.0)
	var al := clampf((1.0 - u) / 0.25, 0.0, 1.0)
	var sc := 0.6 + 0.4 * (1.0 - pow(1.0 - entra, 3.0))
	var col := Color(1.0, 0.25, 0.2) if pericolo else Color(1.0, 0.85, 0.25)
	# i corridoi col numero uscito lampeggiano
	for k in d.get("corridoi", []):
		if not r.corridoi.has(k):
			continue
		var e = Mappa.estremi(k)
		var a: Vector2 = Mappa.centro(e[0])
		var b: Vector2 = Mappa.centro(e[1])
		var dv := (b - a).normalized()
		var p0 := a + dv * Mappa.raggio(e[0]) * 0.8
		var p1 := b - dv * Mappa.raggio(e[1]) * 0.8
		var lamp := 0.5 + 0.5 * sin(tempo * 14.0)
		draw_line(p0, p1, Color(col.r, col.g, col.b, 0.35 * al), 70.0)
		draw_line(p0, p1, Color(1, 1, 0.8, 0.8 * al * lamp), 8.0)
	# il dado
	var lato := 92.0 * sc
	var q := Rect2(c + Vector2(-lato * 0.5, -Mappa.raggio(d.dove) * 0.95 - lato * 0.5), Vector2(lato, lato))
	if pericolo:
		q = q.grow_individual(lato * 0.9, 0, lato * 0.9, 0)
	draw_rect(q.grow(6), Color(0, 0, 0, 0.75 * al))
	draw_rect(q, Color(0.08, 0.07, 0.04, 0.95 * al))
	draw_rect(q, Color(col.r, col.g, col.b, al), false, 6.0)
	_scritta(q.get_center() + Vector2(0, 2), "PERICOLO" if pericolo else str(int(d.v)), int((40 if pericolo else 70) * sc), Color(col.r, col.g, col.b, al))
	if not pericolo and d.get("corridoi", []).is_empty():
		_scritta(q.get_center() + Vector2(0, lato * 0.75), "nessun corridoio", 24, Color(0.8, 0.9, 0.85, al))

func _scritta(centro: Vector2, testo: String, dim: int, col: Color) -> void:
	var f: Font = font_titoli if font_titoli else ThemeDB.fallback_font
	var w := f.get_string_size(testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim).x
	var pos := centro + Vector2(-w * 0.5, dim * 0.35)
	draw_string_outline(f, pos, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, 8, Color(0, 0, 0, col.a))
	draw_string(f, pos, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, col)

func _tracciante(a: Vector2, b: Vector2, u: float, forza: float) -> void:
	# lampo alla bocca dell'arma
	if u < 0.35:
		var f := 1.0 - u / 0.35
		var dirv := (b - a).normalized()
		var bocca := a + dirv * 34.0
		draw_circle(bocca, 16.0 * f * forza, Color(1.0, 0.85, 0.4, 0.85 * f))
		draw_circle(bocca, 8.0 * f * forza, Color(1.0, 1.0, 0.9, f))
		for k in 4:
			var ang := dirv.angle() + (k - 1.5) * 0.45
			draw_line(bocca, bocca + Vector2(cos(ang), sin(ang)) * 28.0 * f * forza, Color(1.0, 0.8, 0.3, 0.8 * f), 3.0, true)
	# scia tracciante: resta tesa fra arma e bersaglio e si spegne piano, così il colpo si vede
	var t1 := clampf(u * 3.0, 0.0, 1.0)
	var t0 := clampf(u * 3.0 - 0.3, 0.0, 1.0)
	var al := 1.0 - u
	var testa := a.lerp(b, t1)
	draw_line(a, testa, Color(1.0, 0.7, 0.25, 0.45 * al), 6.0 * forza, true)
	draw_line(a, testa, Color(1.0, 0.95, 0.7, 0.9 * al), 2.0 * forza, true)
	# proiettile luminoso in testa alla scia
	if t1 < 1.0:
		draw_line(a.lerp(b, t0), testa, Color(1.0, 1.0, 0.9, 1.0), 4.0 * forza, true)
		draw_circle(testa, 5.0 * forza, Color(1.0, 1.0, 0.9, 1.0))
	else:
		# impatto sul bersaglio
		var fi := clampf((u * 3.0 - 1.0) / 1.2, 0.0, 1.0)
		draw_circle(b, (10.0 + 22.0 * fi) * forza, Color(1.0, 0.8, 0.35, 0.6 * (1.0 - fi)))
		draw_circle(b, 6.0 * forza * (1.0 - fi), Color(1.0, 1.0, 0.9, 1.0 - fi))

func _scintille(c: Vector2, u: float, rng: RandomNumberGenerator, col: Color, n: int) -> void:
	if u < 0.3:
		return
	var v := (u - 0.3) / 0.7
	for k in n:
		var ang := rng.randf() * TAU
		var l := rng.randf_range(15, 45)
		var p0 := c + Vector2(cos(ang), sin(ang)) * l * v
		draw_line(p0, p0 + Vector2(cos(ang), sin(ang)) * 10.0 * (1.0 - v), Color(col.r, col.g, col.b, 1.0 - v), 2.0, true)
