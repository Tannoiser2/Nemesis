extends Control
## Nemesis: Retaliation digitale - schermata iniziale e tavolo di gioco.

const VERDE := Color(0.33, 0.95, 0.72)
const VERDE_SCURO := Color(0.05, 0.16, 0.14)
const ROSSO := Color(0.95, 0.25, 0.3)
const GIALLO := Color(0.98, 0.82, 0.2)
const TESTO := Color(0.86, 0.95, 0.93)
const FONDO := Color(0.02, 0.04, 0.05)

var dati: Dictionary
var g: Gioco = null
var font: Font
var font_t: Font
var tema: Theme

# nodi principali
var avvio: Control
var tavolo: Control
var mappa: VistaMappa
var barra: HBoxContainer
var pannello_pg: VBoxContainer
var mano_box: HBoxContainer
var richiesta_box: PanelContainer
var richiesta_testo: Label
var richiesta_opzioni: HFlowContainer
var diario_box: RichTextLabel
var dettaglio: PanelContainer
var fine_box: PanelContainer
var lbl_round: Label
var lbl_stato: Label

var attesa = {}            # richiesta in corso: {pg, tipo, dati}
var carte_scelte: Array = []
var mostra_pg = 0          # personaggio mostrato nel pannello
var tex = {}

func _ready() -> void:
	dati = JSON.parse_string(FileAccess.get_file_as_string("res://dati/carte.json"))
	font = load("res://assets/font/Exo2.ttf")
	font_t = load("res://assets/font/Oxanium.ttf")
	tema = crea_tema()
	theme = tema
	var sfondo = ColorRect.new()
	sfondo.color = FONDO
	sfondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(sfondo)
	crea_avvio()
	var args = OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("prova="):
			call_deferred("prova_automatica", a.substr(6), args)

func crea_tema() -> Theme:
	var t = Theme.new()
	t.default_font = font
	t.default_font_size = 20
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.13, 0.12)
	sb.border_color = Color(0.25, 0.75, 0.6)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	var sbh = sb.duplicate()
	sbh.bg_color = Color(0.09, 0.26, 0.22)
	sbh.border_color = VERDE
	var sbd = sb.duplicate()
	sbd.bg_color = Color(0.04, 0.06, 0.06)
	sbd.border_color = Color(0.2, 0.28, 0.27)
	t.set_stylebox("normal", "Button", sb)
	t.set_stylebox("hover", "Button", sbh)
	var sbp := sbh.duplicate()
	sbp.bg_color = Color(0.12, 0.42, 0.34)
	sbp.border_color = Color(0.7, 1.0, 0.9)
	sbp.set_border_width_all(3)
	t.set_stylebox("pressed", "Button", sbp)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", sbd)
	t.set_color("font_color", "Button", TESTO)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.48, 0.47))
	t.set_color("font_color", "Label", TESTO)
	t.set_font("font", "Button", font_t)
	var pn = StyleBoxFlat.new()
	pn.bg_color = Color(0.02, 0.07, 0.07, 0.94)
	pn.border_color = Color(0.2, 0.6, 0.5)
	pn.set_border_width_all(2)
	pn.set_corner_radius_all(6)
	pn.content_margin_left = 12
	pn.content_margin_right = 12
	pn.content_margin_top = 10
	pn.content_margin_bottom = 10
	t.set_stylebox("panel", "PanelContainer", pn)
	return t

func carica(path: String) -> Texture2D:
	if not tex.has(path):
		tex[path] = load(path) if ResourceLoader.exists(path) else null
	return tex[path]

func etichetta(txt: String, dim := 20, col := TESTO, titolo := false, larghezza := 0.0) -> Label:
	var l = Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", dim)
	l.add_theme_color_override("font_color", col)
	if titolo:
		l.add_theme_font_override("font", font_t)
	if larghezza > 0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = larghezza
	return l

func bottone(txt: String, f: Callable, dim := 20) -> Button:
	var b = Button.new()
	b.text = txt
	b.add_theme_font_size_override("font_size", dim)
	b.pressed.connect(f)
	return b

# =====================================================================
#  Schermata iniziale
# =====================================================================

var scelte_avvio = []     # [{id, ia}]
var modo_avvio = "semi"
var lista_avvio: VBoxContainer

func crea_avvio() -> void:
	avvio = Control.new()
	avvio.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(avvio)
	var img = TextureRect.new()
	img.texture = carica("res://assets/segnalini/copertina.webp")
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.modulate = Color(0.35, 0.45, 0.45)
	avvio.add_child(img)
	var cc = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	avvio.add_child(cc)
	var pn = PanelContainer.new()
	cc.add_child(pn)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pn.add_child(v)
	var tit = etichetta("NEMESIS", 72, VERDE, true)
	tit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tit)
	var sot = etichetta("RETALIATION", 30, Color(0.7, 0.9, 0.85), true)
	sot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sot)
	var desc = etichetta("Una squadra di marine entra in una Struttura infestata dagli Intrusi. C'è una missione da compiere, ma ognuno ha i suoi obiettivi segreti. Prima di tutto bisogna sopravvivere.", 19, TESTO, false, 720)
	v.add_child(desc)
	var hm = HBoxContainer.new()
	hm.add_theme_constant_override("separation", 10)
	v.add_child(hm)
	hm.add_child(etichetta("Modalità:", 20))
	var bsemi = bottone("Semicooperativa (obiettivi segreti)", func(): modo_avvio = "semi"; aggiorna_avvio())
	var bcoop = bottone("Cooperativa / solitario", func(): modo_avvio = "coop"; aggiorna_avvio())
	bsemi.toggle_mode = true
	bcoop.toggle_mode = true
	bsemi.name = "semi"
	bcoop.name = "coop"
	hm.add_child(bsemi)
	hm.add_child(bcoop)
	v.add_child(etichetta("Squadra (da 1 a 5 personaggi):", 20, GIALLO, true))
	lista_avvio = VBoxContainer.new()
	v.add_child(lista_avvio)
	var ha = HBoxContainer.new()
	ha.add_theme_constant_override("separation", 10)
	v.add_child(ha)
	ha.add_child(bottone("+ Aggiungi personaggio", aggiungi_pg))
	ha.add_child(bottone("- Togli", func():
		if scelte_avvio.size() > 1:
			scelte_avvio.pop_back()
			aggiorna_avvio()))
	var go = bottone("INIZIA LA MISSIONE", inizia, 30)
	go.custom_minimum_size.y = 64
	v.add_child(go)
	scelte_avvio = [{"id": "recon", "ia": false}, {"id": "officer", "ia": true}, {"id": "medical_support", "ia": true}]
	aggiorna_avvio()

func aggiungi_pg() -> void:
	if scelte_avvio.size() >= 5:
		return
	for d in dati.personaggi:
		if not scelte_avvio.any(func(s): return s.id == d.id):
			scelte_avvio.append({"id": d.id, "ia": true})
			break
	aggiorna_avvio()

func aggiorna_avvio() -> void:
	(avvio.find_child("semi", true, false) as Button).button_pressed = modo_avvio == "semi"
	(avvio.find_child("coop", true, false) as Button).button_pressed = modo_avvio == "coop"
	for c in lista_avvio.get_children():
		c.queue_free()
	for j in scelte_avvio.size():
		var s: Dictionary = scelte_avvio[j]
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var tr = TextureRect.new()
		tr.texture = carica("res://assets/segnalini/ritratto_%s.webp" % s.id)
		tr.custom_minimum_size = Vector2(64, 56)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		h.add_child(tr)
		var ob = OptionButton.new()
		ob.custom_minimum_size.x = 300
		ob.add_theme_font_size_override("font_size", 20)
		var k = 0
		for d in dati.personaggi:
			ob.add_item(d.nome, k)
			if d.id == s.id:
				ob.select(k)
			k += 1
		ob.item_selected.connect(func(x):
			var id: String = dati.personaggi[x].id
			for other in scelte_avvio:
				if other.id == id:
					other.id = s.id
			s.id = id
			aggiorna_avvio())
		h.add_child(ob)
		var b = bottone("Giocatore umano" if not s.ia else "Computer", func(): s.ia = not s.ia; aggiorna_avvio())
		b.custom_minimum_size.x = 220
		h.add_child(b)
		lista_avvio.add_child(h)

func inizia(seme := -1) -> void:
	g = Gioco.new(dati)
	g.ia = IA.new()
	var op = {"modo": modo_avvio}
	if seme >= 0:
		op.seme = seme
	g.prepara(scelte_avvio, op)
	g.richiesta.connect(_su_richiesta)
	g.cambiato.connect(aggiorna)
	g.messaggio.connect(_su_messaggio)
	g.finita.connect(_su_fine)
	g.dado.connect(_su_dado)
	avvio.queue_free()
	crea_tavolo()
	for p in g.pg:
		if not p.ia:
			mostra_pg = p.i
			break
	aggiorna()
	g.gioca()

# =====================================================================
#  Tavolo
# =====================================================================

func crea_tavolo() -> void:
	tavolo = Control.new()
	tavolo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(tavolo)
	var v = VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.add_theme_constant_override("separation", 4)
	tavolo.add_child(v)
	# barra superiore
	var pb = PanelContainer.new()
	v.add_child(pb)
	barra = HBoxContainer.new()
	barra.add_theme_constant_override("separation", 14)
	pb.add_child(barra)
	# centro: mappa + pannello del personaggio
	var h = HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 4)
	v.add_child(h)
	mappa = VistaMappa.new()
	mappa.r = g
	mappa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mappa.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mappa.cliccato.connect(_su_clic_mappa)
	h.add_child(mappa)
	var dx = PanelContainer.new()
	dx.custom_minimum_size.x = 430
	h.add_child(dx)
	pannello_pg = VBoxContainer.new()
	pannello_pg.add_theme_constant_override("separation", 6)
	dx.add_child(pannello_pg)
	# mano
	var pm = PanelContainer.new()
	pm.custom_minimum_size.y = 250
	v.add_child(pm)
	var hm = HBoxContainer.new()
	hm.add_theme_constant_override("separation", 8)
	pm.add_child(hm)
	mano_box = HBoxContainer.new()
	mano_box.add_theme_constant_override("separation", 8)
	mano_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hm.add_child(mano_box)
	diario_box = RichTextLabel.new()
	diario_box.custom_minimum_size = Vector2(430, 0)
	diario_box.scroll_following = true
	diario_box.bbcode_enabled = true
	diario_box.add_theme_font_size_override("normal_font_size", 16)
	hm.add_child(diario_box)
	# richiesta (sovrapposta alla mappa, in basso)
	richiesta_box = PanelContainer.new()
	richiesta_box.visible = false
	tavolo.add_child(richiesta_box)
	var rv = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	richiesta_box.add_child(rv)
	richiesta_testo = etichetta("", 22, GIALLO, true, 700)
	rv.add_child(richiesta_testo)
	richiesta_opzioni = HFlowContainer.new()
	richiesta_opzioni.custom_minimum_size.x = 700
	richiesta_opzioni.add_theme_constant_override("h_separation", 8)
	richiesta_opzioni.add_theme_constant_override("v_separation", 8)
	rv.add_child(richiesta_opzioni)
	# dettaglio carta (ingrandimento)
	dettaglio = PanelContainer.new()
	dettaglio.visible = false
	tavolo.add_child(dettaglio)
	resized.connect(_posiziona)
	call_deferred("_posiziona")
	mappa.call_deferred("adatta")

func _posiziona() -> void:
	if richiesta_box == null:
		return
	var ms = mappa.get_global_rect()
	richiesta_box.reset_size()
	var w = richiesta_box.get_combined_minimum_size()
	richiesta_box.position = Vector2(ms.position.x + (ms.size.x - w.x) * 0.5, ms.position.y + 8)

func aggiorna() -> void:
	if g == null or tavolo == null:
		return
	aggiorna_barra()
	aggiorna_pannello()
	aggiorna_mano()
	mappa.queue_redraw()

func aggiorna_barra() -> void:
	for c in barra.get_children():
		c.queue_free()
	var fasi = {"preparazione": "Preparazione", "giocatori": "Fase dei giocatori", "intrusi": "Fase degli Intrusi", "evento": "Fase Evento", "pulizia": "Pulizia", "fine": "Fine della partita"}
	barra.add_child(etichetta("ROUND %d/14" % g.round, 26, VERDE, true))
	barra.add_child(etichetta(fasi.get(g.fase, ""), 20, TESTO))
	var lander_txt = {"volo": "Lander al round %d" % g.lander_round, "atterrato": "Lander ATTERRATO", "distrutto": "Lander abbattuto", "partito": "Lander partito"}[g.lander]
	barra.add_child(etichetta(lander_txt, 20, GIALLO))
	if g.auto_round >= 0:
		barra.add_child(etichetta("AUTODISTRUZIONE al round %d" % g.auto_round, 20, ROSSO, true))
	var sv = "Supporto vitale: "
	for s in ["A", "B", "C"]:
		sv += s + (" ON  " if g.supporto_attivo(s) else " off  ")
	barra.add_child(etichetta(sv, 19, Color(0.6, 0.9, 1.0)))
	barra.add_child(etichetta("Ibernatorio " + ("ON" if g.hib_attivo else "off"), 19, Color(0.8, 0.7, 1.0)))
	barra.add_child(etichetta("Regina " + ("viva, colpi %d/5" % g.regina_colpi if g.regina_viva else "MORTA"), 19, ROSSO))
	barra.add_child(etichetta("Uova %d" % g.uova, 19, TESTO))
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barra.add_child(sp)
	var bc = bottone("Missione", mostra_missione, 18)
	barra.add_child(bc)
	barra.add_child(bottone("Centra mappa", func(): mappa.adatta(), 18))

func pg_attivo_umano() -> int:
	if not attesa.is_empty() and attesa.pg >= 0 and not g.pg[attesa.pg].ia:
		return attesa.pg
	return mostra_pg

func aggiorna_pannello() -> void:
	for c in pannello_pg.get_children():
		c.queue_free()
	# schede dei personaggi
	var hs = HFlowContainer.new()
	hs.add_theme_constant_override("h_separation", 4)
	pannello_pg.add_child(hs)
	for p in g.pg:
		var b = Button.new()
		b.custom_minimum_size = Vector2(76, 60)
		b.icon = carica("res://assets/segnalini/ritratto_%s.webp" % p.id)
		b.expand_icon = true
		b.tooltip_text = p.nome
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(p.colore).darkened(0.6)
		sb.border_color = Color(p.colore) if p.i != mostra_pg else Color.WHITE
		sb.set_border_width_all(4 if p.i == mostra_pg else 2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		if p.stato != "attivo":
			b.modulate = Color(0.5, 0.5, 0.5)
		var ii: int = p.i
		b.pressed.connect(func(): mostra_pg = ii; aggiorna())
		hs.add_child(b)
	var p: Dictionary = g.pg[mostra_pg]
	var stati = {"attivo": "", "morto": " - MORTO", "lander": " - sul Lander", "fuggito": " - FUGGITO", "ibernato": " - IBERNATO"}
	pannello_pg.add_child(etichetta("%s%s" % [p.nome.to_upper(), stati[p.stato]], 26, Color(p.colore), true))
	pannello_pg.add_child(etichetta("Giocatore %d - %s - grado %d" % [p.numero, "computer" if p.ia else "umano", p.rango], 17, Color(0.7, 0.8, 0.8)))
	# salute
	pannello_pg.add_child(_barra_salute(p))
	var ho = HBoxContainer.new()
	ho.add_theme_constant_override("separation", 10)
	ho.add_child(etichetta("Ossigeno %d/7%s" % [p.oss, " SOFFOCA!" if p.soffoca else ""], 19, Color(0.5, 0.85, 1.0) if not p.soffoca else ROSSO))
	ho.add_child(etichetta("Mazzo %d  Scarti %d" % [p.mazzo.size(), p.scarti.size()], 17, Color(0.7, 0.8, 0.8)))
	pannello_pg.add_child(ho)
	var extra = []
	if p.larva and (not p.ia or g.finita_partita):
		extra.append("LARVA")
	if p.dati:
		extra.append("Dati")
	if p.uova > 0:
		extra.append("Uova %d" % p.uova)
	if not extra.is_empty():
		pannello_pg.add_child(etichetta(", ".join(extra), 18, GIALLO))
	# equipaggiamento
	var eq = HFlowContainer.new()
	eq.add_theme_constant_override("h_separation", 6)
	eq.add_theme_constant_override("v_separation", 6)
	pannello_pg.add_child(eq)
	for o in g.tutti_oggetti(p):
		eq.add_child(_miniatura_oggetto(o, p))
	for f in p.ferite:
		eq.add_child(_miniatura_carta(f.img, f.nome, f.testo, Vector2(70, 100)))
	# cintura
	var cin = HBoxContainer.new()
	cin.add_child(etichetta("Cintura:", 17))
	for gt in p.cintura:
		cin.add_child(_icona_gettone(gt))
	pannello_pg.add_child(cin)
	# obiettivi (solo per l'umano a cui appartengono)
	if not p.ia or g.finita_partita:
		if g.modo != "coop":
			var hob = HBoxContainer.new()
			hob.add_theme_constant_override("separation", 6)
			for k in p.obiettivi.size():
				var o: Dictionary = p.obiettivi[k]
				var m = _miniatura_carta(o.img, o.nome, o.testo, Vector2(80, 110))
				if p.scelto >= 0 and p.scelto != k:
					m.modulate = Color(0.35, 0.35, 0.35)
				hob.add_child(m)
			pannello_pg.add_child(hob)
	# azioni base (solo quando tocca a un umano)
	if attesa.get("tipo", "") == "azione" and attesa.pg == mostra_pg:
		pannello_pg.add_child(etichetta("AZIONI (azioni fatte: %d/2)" % p.azioni, 19, VERDE, true))
		var gr = GridContainer.new()
		gr.columns = 2
		gr.add_theme_constant_override("h_separation", 6)
		gr.add_theme_constant_override("v_separation", 6)
		pannello_pg.add_child(gr)
		for a in attesa.dati.opzioni:
			var t: String = a.testo + ("" if a.costo == 0 else "  (%d carte)" % a.costo)
			var b = bottone(t, func(): _rispondi({"id": a.id}), 16)
			b.disabled = not a.ok
			b.custom_minimum_size = Vector2(200, 40)
			b.clip_text = false
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			gr.add_child(b)
		if g.modo != "coop" and p.scelto < 0:
			var hb = HBoxContainer.new()
			for k in 2:
				var kk = k
				hb.add_child(bottone("Scegli: " + p.obiettivi[k].nome, func(): _rispondi({"tipo": "obiettivo", "k": kk}), 16))
			pannello_pg.add_child(hb)

func _barra_salute(p: Dictionary) -> Control:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	var cols = [Color(0.25, 0.8, 0.4), Color(0.95, 0.75, 0.2), Color(0.9, 0.25, 0.25)]
	for k in 10:
		var c = ColorRect.new()
		c.custom_minimum_size = Vector2(30, 26)
		var sez = mini(int(k / 3), 2)
		var col: Color = cols[sez]
		if g.coperta(p, k):
			col = Color(0.15, 0.15, 0.15)
		elif k < p.salute:
			col = col.darkened(0.7)
		c.color = col
		if k == p.salute:
			var seg = ColorRect.new()
			seg.color = Color.WHITE
			seg.custom_minimum_size = Vector2(10, 10)
			seg.position = Vector2(10, 8)
			c.add_child(seg)
		h.add_child(c)
	h.add_child(etichetta({"sano": " illeso", "ferito": " ferito", "pesante": " grave"}[g.stato_salute(p)], 17))
	return h

func _icona_gettone(gt) -> Control:
	var nomi = {"M": "munizioni", "O": "ossigeno", "K": "medikit", "G": "granata"}
	var tr = TextureRect.new()
	tr.custom_minimum_size = Vector2(40, 40)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if gt != null:
		var n: String = nomi[gt.t]
		if gt.t == "M" and gt.get("v", 2) == 1:
			n = "munizioni_mezze"
		tr.texture = carica("res://assets/segnalini/%s.webp" % n)
	else:
		tr.modulate = Color(1, 1, 1, 0.15)
		tr.texture = carica("res://assets/segnalini/sicurezza.webp")
	return tr

func _miniatura_oggetto(o: Dictionary, p: Dictionary) -> Control:
	var orizz: bool = o.tipo == "pesante"
	var dimv = Vector2(150, 102) if orizz else Vector2(72, 104)
	var m = _miniatura_carta(o.img, o.nome, o.testo, dimv, orizz)
	var info = []
	var mu: int = g.munizioni_arma(p, o)
	if "distanza" in o.tratti and mu < 90:
		info.append("Mun. %d" % mu)
	if o.guasto:
		info.append("GUASTO")
	if not info.is_empty():
		var l = etichetta(" ".join(info), 15, GIALLO if not o.guasto else ROSSO, true)
		l.position = Vector2(4, 2)
		m.add_child(l)
	return m

func _miniatura_carta(img: String, nome: String, testo: String, dim: Vector2, ruota := false) -> Control:
	var b = TextureButton.new()
	b.custom_minimum_size = dim
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.texture_normal = carica("res://assets/carte/%s.webp" % img)
	b.tooltip_text = nome + "\n" + testo
	b.pressed.connect(func(): mostra_dettaglio(img, nome, testo))
	return b

func aggiorna_mano() -> void:
	for c in mano_box.get_children():
		c.queue_free()
	var i = pg_attivo_umano()
	var p: Dictionary = g.pg[i]
	if p.ia and not g.finita_partita:
		mano_box.add_child(etichetta("La mano di %s è nascosta." % p.nome, 20, Color(0.6, 0.7, 0.7)))
		return
	var tipo: String = attesa.get("tipo", "")
	var in_turno: bool = tipo == "azione" and attesa.pg == i
	var in_scelta: bool = tipo == "carte" and attesa.pg == i
	var filtro: Array = attesa.dati.get("filtro", []) if in_scelta else []
	for j in p.mano.size():
		var c: Dictionary = p.mano[j]
		var box = _carta_mano(c, j, in_turno, in_scelta, j in filtro)
		mano_box.add_child(box)
	if in_scelta:
		var n: int = attesa.dati.get("n", 1)
		var mn: int = attesa.dati.get("min", n)
		var ok = bottone("Conferma (%d)" % carte_scelte.size(), func(): _rispondi(carte_scelte.duplicate()), 18)
		ok.disabled = carte_scelte.size() < mn or carte_scelte.size() > n
		mano_box.add_child(ok)

func _carta_mano(c: Dictionary, j: int, in_turno: bool, in_scelta: bool, selezionabile: bool) -> Control:
	var box = Control.new()
	box.custom_minimum_size = Vector2(160, 232)
	var b = TextureButton.new()
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.texture_normal = carica("res://assets/carte/%s.webp" % c.img)
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_child(b)
	var giocabile: bool = in_turno and g.carta_giocabile(pg_attivo_umano(), c)
	if c.k == "azione":
		# testo italiano sulla carta originale
		var pn = PanelContainer.new()
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0.02, 0.05, 0.06, 0.88)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		pn.add_theme_stylebox_override("panel", sb)
		pn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pn.position = Vector2(0, 118)
		pn.size = Vector2(160, 114)
		var vv = VBoxContainer.new()
		vv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pn.add_child(vv)
		var t = etichetta(c.nome.to_upper(), 14, GIALLO, true, 150)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vv.add_child(t)
		var d = etichetta(c.testo, 11, TESTO, false, 150)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vv.add_child(d)
		box.add_child(pn)
	else:
		var t = etichetta("CONTAMINAZIONE\n(non si può scartare per pagare)", 13, ROSSO, true, 150)
		t.position = Vector2(4, 150)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(t)
	if in_scelta:
		if not selezionabile:
			box.modulate = Color(0.4, 0.4, 0.4)
		elif j in carte_scelte:
			box.modulate = Color(1.0, 0.85, 0.4)
			box.position.y = -10
		b.pressed.connect(func():
			if not selezionabile:
				return
			if j in carte_scelte:
				carte_scelte.erase(j)
			else:
				carte_scelte.append(j)
			aggiorna_mano())
	elif in_turno:
		if not giocabile:
			box.modulate = Color(0.55, 0.55, 0.55)
		b.pressed.connect(func():
			if giocabile:
				_rispondi({"tipo": "carta", "carta": j})
			else:
				mostra_dettaglio(c.img, c.get("nome", "Contaminazione"), c.get("testo", "")))
	else:
		b.pressed.connect(func(): mostra_dettaglio(c.img, c.get("nome", "Contaminazione"), c.get("testo", "")))
	return box

func mostra_dettaglio(img: String, nome: String, testo: String) -> void:
	for c in dettaglio.get_children():
		c.queue_free()
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	dettaglio.add_child(h)
	var tr = TextureRect.new()
	tr.texture = carica("res://assets/carte/%s.webp" % img)
	tr.custom_minimum_size = Vector2(380, 520)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(tr)
	var v = VBoxContainer.new()
	v.add_child(etichetta(nome.to_upper(), 28, GIALLO, true, 380))
	v.add_child(etichetta(testo, 21, TESTO, false, 380))
	v.add_child(bottone("Chiudi", func(): dettaglio.visible = false))
	h.add_child(v)
	dettaglio.visible = true
	dettaglio.reset_size()
	dettaglio.position = (size - dettaglio.get_combined_minimum_size()) * 0.5

func mostra_missione() -> void:
	if g.compiti.is_empty():
		return
	var c: Dictionary = g.compiti[0]
	var testo = ""
	for x in g.compiti:
		testo += x.nome + ": " + x.testo + ("  [COMPIUTO]" if g.condizione_compito(x) else "") + "\n"
	mostra_dettaglio(c.img, "Missione", testo)

# =====================================================================
#  Richieste del motore
# =====================================================================

func _su_richiesta(i: int, tipo: String, d: Dictionary) -> void:
	attesa = {"pg": i, "tipo": tipo, "dati": d}
	carte_scelte = []
	mostra_pg = i
	mappa.evidenzia = {}
	for c in richiesta_opzioni.get_children():
		c.queue_free()
	richiesta_box.visible = false
	match tipo:
		"azione":
			richiesta_testo.text = "Tocca a %s: gioca una carta dalla mano o scegli un'azione." % g.pg[i].nome
			richiesta_box.visible = true
		"opzione":
			richiesta_testo.text = "%s: %s" % [g.pg[i].nome, d.testo]
			for o in d.opzioni:
				var b = bottone(o.testo, func(): _rispondi(o.id), 18)
				b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				b.custom_minimum_size.x = 220
				richiesta_opzioni.add_child(b)
				if o.get("stanza", "") != "":
					mappa.evidenzia[o.stanza] = true
				if o.get("corr", "") != "":
					mappa.evidenzia[o.corr] = true
			if d.get("annulla", false):
				richiesta_opzioni.add_child(bottone("Annulla", func(): _rispondi(null), 18))
			richiesta_box.visible = true
		"si_no":
			richiesta_testo.text = "%s: %s" % [g.pg[i].nome, d.testo]
			richiesta_opzioni.add_child(bottone("Sì", func(): _rispondi(true), 20))
			richiesta_opzioni.add_child(bottone("No", func(): _rispondi(false), 20))
			richiesta_box.visible = true
		"carte":
			richiesta_testo.text = "%s: %s" % [g.pg[i].nome, d.testo]
			if d.get("min", 1) == 0:
				richiesta_opzioni.add_child(bottone("Non scartare niente", func(): _rispondi([]), 18))
			else:
				richiesta_opzioni.add_child(bottone("Annulla", func(): _rispondi(null), 18))
			richiesta_box.visible = true
	aggiorna()
	call_deferred("_posiziona")

func _rispondi(v) -> void:
	attesa = {}
	mappa.evidenzia = {}
	richiesta_box.visible = false
	g.rispondi(v)
	aggiorna()

func _su_clic_mappa(cosa: String, chiave: String) -> void:
	if attesa.get("tipo", "") == "opzione":
		for o in attesa.dati.opzioni:
			if o.get("stanza", "") == chiave or o.get("corr", "") == chiave:
				_rispondi(o.id)
				return
	if cosa == "stanza" and g.stanze.has(chiave):
		var d: Dictionary = g.def_stanza(g.stanze[chiave].def)
		var img: String = d.get("img", "")
		if img != "":
			mostra_stanza(chiave)

func mostra_stanza(s: String) -> void:
	for c in dettaglio.get_children():
		c.queue_free()
	var d: Dictionary = g.def_stanza(g.stanze[s].def)
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	dettaglio.add_child(h)
	var tr = TextureRect.new()
	tr.texture = carica("res://assets/stanze/%s.webp" % d.img)
	tr.custom_minimum_size = Vector2(420, 420)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(tr)
	var v = VBoxContainer.new()
	v.add_child(etichetta(d.nome.to_upper(), 28, GIALLO, true, 380))
	v.add_child(etichetta("Sezione %s" % Mappa.sezione(s), 19, VERDE))
	v.add_child(etichetta(d.testo, 21, TESTO, false, 380))
	v.add_child(bottone("Chiudi", func(): dettaglio.visible = false))
	h.add_child(v)
	dettaglio.visible = true
	dettaglio.reset_size()
	dettaglio.position = (size - dettaglio.get_combined_minimum_size()) * 0.5

func _su_messaggio(t: String, k: String) -> void:
	if diario_box == null:
		return
	var col = {"pericolo": "#ff8a7a", "morte": "#ff4d5a", "intruso": "#9df5c8", "uccisione": "#ffe27a", "fase": "#5ff0c0", "evento": "#ffb347", "fuga": "#8fd0ff", "dado": "#c8c8ff", "esplora": "#b0ffb0"}.get(k, "#d8ecea")
	diario_box.append_text("[color=%s]%s[/color]\n" % [col, t])

func _su_dado(tipo: String, v) -> void:
	pass

func _su_fine(e: Dictionary) -> void:
	fine_box = PanelContainer.new()
	tavolo.add_child(fine_box)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	fine_box.add_child(v)
	v.add_child(etichetta("FINE DELLA MISSIONE", 40, VERDE, true))
	if e.get("coop", false):
		v.add_child(etichetta("MISSIONE COMPIUTA!" if e.vinto else "La missione è fallita.", 30, GIALLO if e.vinto else ROSSO, true))
	for p in g.pg:
		var esito = "morto"
		if p.i in e.vivi:
			esito = "sopravvissuto (" + {"navetta": "Navetta di salvataggio", "lander": "Lander", "ibernato": "ibernato"}.get(p.fuga, "") + ")"
		var vince: bool = p.i in e.vincitori
		var riga = "%s: %s%s" % [p.nome, esito, "  -  VINCE" if vince else ""]
		if not e.get("coop", false) and e.obiettivi.has(p.i):
			riga += "  [obiettivo: %s]" % e.obiettivi[p.i]
		v.add_child(etichetta(riga, 22, GIALLO if vince else TESTO, false, 760))
	v.add_child(bottone("Nuova partita", func(): get_tree().reload_current_scene(), 24))
	fine_box.reset_size()
	fine_box.position = (size - fine_box.get_combined_minimum_size()) * 0.5
	aggiorna()

# =====================================================================
#  Prove automatiche (screenshot)
# =====================================================================

func prova_automatica(quale: String, args: Array) -> void:
	var foto = ""
	for a in args:
		if a.begins_with("foto="):
			foto = a.substr(5)
	match quale:
		"avvio":
			pass
		"tavolo", "partita":
			scelte_avvio = [{"id": "recon", "ia": quale == "partita"}, {"id": "officer", "ia": true}, {"id": "heavy_gun_operator", "ia": true}]
			inizia(7)
			g.veloce = true
			var turni = 0
			for a in args:
				if a.begins_with("turni="):
					turni = int(a.substr(6))
			# lascia giocare il computer per qualche turno, poi fotografa
			for k in 400:
				await get_tree().process_frame
				if quale == "tavolo" and not attesa.is_empty():
					if turni <= 0:
						break
					turni -= 1
					_rispondi(g.ia.decidi(g, attesa.pg, attesa.tipo, attesa.dati) if attesa.tipo != "azione" else g.ia.scegli_azione(g, attesa.pg, attesa.dati.opzioni))
	for k in 12:
		await get_tree().process_frame
	if mappa:
		print("MAPPA ", mappa.size, " zoom ", mappa.zoom, " off ", mappa.offset, " stanze ", g.stanze.size())
	if foto != "":
		get_viewport().get_texture().get_image().save_png(foto)
		get_tree().quit()
