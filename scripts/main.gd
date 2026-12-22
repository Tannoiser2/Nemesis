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
var barra: HFlowContainer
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
# --- rete: tavolo che ospita i giocatori online (telefoni o altri schermi) oppure schermo di un ospite
var rete: Rete
var par = {}
var ospite = false          # questo schermo è un giocatore online nella stanza di un altro
var ospite_slot = -1
var ospite_req = ""         # richiesta a cui l'ospite ha già risposto
var ospite_fine = false
var posti = {}              # slot -> nome di chi si è seduto (telefono o online)
var req_id = 0
var da_pubblicare = false
var t_pubblica = 0.0
var stanza_box: PanelContainer
var cont3d: SubViewportContainer
var vista3d: Vista3D
var in_3d = false
var suoni: Suoni
var entra_box: Control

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
	rete = Rete.new()
	add_child(rete)
	suoni = Suoni.new()
	add_child(suoni)
	rete.evento.connect(_evento_rete)
	par = rete.parametri()
	if par.has("s"):
		crea_entra()
	else:
		crea_avvio()
		if par.get("prova", "") == "online":
			scelte_avvio = [{"id": "recon", "ia": false, "remoto": true}, {"id": "officer", "ia": true}]
			modo_avvio = "coop"
			call_deferred("inizia")
	var args = OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("prova="):
			call_deferred("prova_automatica", a.substr(6), args)

func crea_tema() -> Theme:
	var t = Theme.new()
	t.default_font = font
	t.default_font_size = 20
	var bt := func(nome: String, m := 10, cm := 12) -> StyleBoxTexture:
		var s := StyleBoxTexture.new()
		s.texture = load("res://assets/ui/%s.png" % nome)
		s.texture_margin_left = m
		s.texture_margin_right = m
		s.texture_margin_top = m
		s.texture_margin_bottom = m
		s.content_margin_left = cm
		s.content_margin_right = cm
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	t.set_stylebox("normal", "Button", bt.call("bottone"))
	t.set_stylebox("hover", "Button", bt.call("bottone_su"))
	t.set_stylebox("pressed", "Button", bt.call("bottone_giu"))
	t.set_stylebox("disabled", "Button", bt.call("bottone_off"))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TESTO)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", Color(0.38, 0.46, 0.45))
	t.set_color("font_color", "Label", TESTO)
	t.set_font("font", "Button", font_t)
	var pn: StyleBoxTexture = bt.call("pannello", 20, 16)
	pn.content_margin_top = 12
	pn.content_margin_bottom = 12
	t.set_stylebox("panel", "PanelContainer", pn)
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color(0.02, 0.07, 0.07, 0.96)
	tip.border_color = Color(0.3, 0.8, 0.65)
	tip.set_border_width_all(1)
	tip.set_content_margin_all(8)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TESTO)
	return t

func carica(path: String) -> Texture2D:
	if not tex.has(path):
		tex[path] = Testi.carica_tradotta(path)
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
var razza_avvio = "base"
var xyr_avvio = false
var stile_ia := "ambiziosi"   # compagni IA: ambiziosi (missione e obiettivo) o prudenti
var compiti_avvio = 0     # cooperativa: numero di Compiti (0 = uno per personaggio, come da regolamento)
var lista_avvio: VBoxContainer

func crea_avvio() -> void:
	avvio = Control.new()
	avvio.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(avvio)
	var img = TextureRect.new()
	img.texture = carica("res://assets/segnalini/copertina_it.webp")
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
	var hc = HBoxContainer.new()
	hc.add_theme_constant_override("separation", 10)
	hc.name = "riga_compiti"
	v.add_child(hc)
	hc.add_child(etichetta("Compiti (cooperativa):", 20))
	for d in [[1, "Facile: 1"], [2, "Media: 2"], [0, "Regolamento: 1 per personaggio"]]:
		var n: int = d[0]
		var bc = bottone(d[1], func(): compiti_avvio = n; aggiorna_avvio())
		bc.toggle_mode = true
		bc.name = "compiti_%d" % n
		hc.add_child(bc)
	var hi = HBoxContainer.new()
	hi.add_theme_constant_override("separation", 10)
	v.add_child(hi)
	hi.add_child(etichetta("Compagni IA:", 20))
	for d in [["ambiziosi", "Ambiziosi: inseguono missione e obiettivo"], ["prudenti", "Prudenti: pensano a sopravvivere"]]:
		var stile: String = d[0]
		var bi = bottone(d[1], func(): stile_ia = stile; aggiorna_avvio())
		bi.toggle_mode = true
		bi.name = "ia_" + stile
		hi.add_child(bi)
	var hr = HBoxContainer.new()
	hr.add_theme_constant_override("separation", 10)
	v.add_child(hr)
	hr.add_child(etichetta("Intrusi:", 20))
	var bb = bottone("Base (Primeblood)", func(): razza_avvio = "base"; aggiorna_avvio())
	var bn = bottone("Culto Neoflesh (espansione)", func(): razza_avvio = "neoflesh"; aggiorna_avvio())
	var bs = bottone("Sangrevores (espansione)", func(): razza_avvio = "sangrevori"; aggiorna_avvio())
	bb.toggle_mode = true
	bn.toggle_mode = true
	bs.toggle_mode = true
	bb.name = "razza_base"
	bn.name = "razza_neo"
	bs.name = "razza_sang"
	hr.add_child(bb)
	hr.add_child(bn)
	hr.add_child(bs)
	var bx = bottone("+ Xyrian (terza fazione)", func(): xyr_avvio = not xyr_avvio; aggiorna_avvio())
	bx.toggle_mode = true
	bx.name = "xyrian"
	hr.add_child(bx)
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
	(avvio.find_child("razza_base", true, false) as Button).button_pressed = razza_avvio == "base"
	(avvio.find_child("razza_neo", true, false) as Button).button_pressed = razza_avvio == "neoflesh"
	(avvio.find_child("razza_sang", true, false) as Button).button_pressed = razza_avvio == "sangrevori"
	(avvio.find_child("xyrian", true, false) as Button).button_pressed = xyr_avvio
	for st in ["ambiziosi", "prudenti"]:
		(avvio.find_child("ia_" + st, true, false) as Button).button_pressed = stile_ia == st
	for n in [0, 1, 2]:
		(avvio.find_child("compiti_%d" % n, true, false) as Button).button_pressed = compiti_avvio == n
	(avvio.find_child("riga_compiti", true, false) as Control).visible = modo_avvio == "coop"
	for c in lista_avvio.get_children():
		c.queue_free()
	for j in scelte_avvio.size():
		var s: Dictionary = scelte_avvio[j]
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var tr = TextureRect.new()
		tr.texture = carica("res://assets/segnalini/ritratto_%s.webp" % (s.id if s.get("origine", "consultant") == "consultant" or s.id != "contractor" else "contr_" + s.origine))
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
		if s.id == "contractor":
			# origine dell'Appaltatore (espansione)
			var oo = OptionButton.new()
			oo.custom_minimum_size.x = 230
			oo.add_theme_font_size_override("font_size", 18)
			var kk = 0
			for o in dati.get("origini_appaltatore", []):
				oo.add_item(o.nome, kk)
				if o.id == s.get("origine", "consultant"):
					oo.select(kk)
				kk += 1
			oo.item_selected.connect(func(x):
				s.origine = dati.origini_appaltatore[x].id
				aggiorna_avvio())
			h.add_child(oo)
		var tipo_txt = "Computer" if s.ia else ("Telefono / online" if s.get("remoto", false) else "Giocatore qui")
		var b = bottone(tipo_txt, func():
			if s.ia:
				s.ia = false
				s.remoto = false
			elif not s.get("remoto", false):
				s.remoto = true
			else:
				s.remoto = false
				s.ia = true
			aggiorna_avvio())
		b.custom_minimum_size.x = 260
		h.add_child(b)
		lista_avvio.add_child(h)

func inizia(seme := -1) -> void:
	if g != null:
		g.eff = null   # libera la partita precedente (riferimento circolare)
	g = Gioco.new(dati)
	g.ia = IA.new()
	# Ambiziosi: inseguono missione e obiettivo, e a ogni turno il pianificatore valuta se è il caso di rischiare;
	# Prudenti: pensano sempre e solo a sopravvivere
	g.ia.opz["impegno"] = 1 if stile_ia == "ambiziosi" else 0
	g.ia.opz["cambia_modo"] = 0   # Ambiziosi: sempre in missione, senza ripiegare sul modo prudente
	var op = {"modo": modo_avvio, "razza": razza_avvio, "xyrian": xyr_avvio}
	if modo_avvio == "coop" and compiti_avvio > 0:
		op.compiti_coop = mini(compiti_avvio, scelte_avvio.size())
	if seme >= 0:
		op.seme = seme
	g.prepara(scelte_avvio, op)
	for j in scelte_avvio.size():
		g.pg[j].remoto = scelte_avvio[j].get("remoto", false) and not scelte_avvio[j].ia
	g.richiesta.connect(_su_richiesta)
	g.cambiato.connect(aggiorna)
	g.messaggio.connect(_su_messaggio)
	g.finita.connect(_su_fine)
	g.dado.connect(_su_dado)
	g.carta.connect(_su_carta)
	g.fx.connect(_su_fx)
	suoni.r = g
	avvio.queue_free()
	crea_tavolo()
	for p in g.pg:
		if not p.ia and not p.get("remoto", false):
			mostra_pg = p.i
			break
	if g.pg.any(func(p): return p.get("remoto", false)) and rete.web:
		rete.avvia("")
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
	v.add_theme_constant_override("separation", 6)
	v.offset_left = 6
	v.offset_right = -6
	v.offset_top = 6
	v.offset_bottom = -6
	tavolo.add_child(v)
	# barra superiore: tracciato dei round e stato della Struttura
	var pb = PanelContainer.new()
	pb.add_theme_stylebox_override("panel", stile("pannello", 20, 12))
	v.add_child(pb)
	barra = HFlowContainer.new()
	barra.add_theme_constant_override("h_separation", 18)
	barra.add_theme_constant_override("v_separation", 4)
	pb.add_child(barra)
	# centro: mappa + plancia del personaggio
	var h = HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	area_mappa = Control.new()
	area_mappa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area_mappa.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area_mappa.custom_minimum_size = Vector2(300, 200)
	h.add_child(area_mappa)
	mappa = VistaMappa.new()
	mappa.r = g
	mappa.set_anchors_preset(Control.PRESET_FULL_RECT)
	mappa.cliccato.connect(_su_clic_mappa)
	area_mappa.add_child(mappa)
	cont3d = SubViewportContainer.new()
	cont3d.stretch = true
	cont3d.set_anchors_preset(Control.PRESET_FULL_RECT)
	cont3d.visible = false
	area_mappa.add_child(cont3d)
	# diario sovrapposto alla mappa, in alto a sinistra
	diario_pn = PanelContainer.new()
	var sbd := StyleBoxFlat.new()
	sbd.bg_color = Color(0.01, 0.04, 0.05, 0.72)
	sbd.border_color = Color(0.2, 0.5, 0.42, 0.6)
	sbd.border_width_left = 2
	sbd.set_content_margin_all(8)
	diario_pn.add_theme_stylebox_override("panel", sbd)
	diario_pn.mouse_filter = Control.MOUSE_FILTER_STOP
	diario_pn.position = Vector2(10, 10)
	area_mappa.add_child(diario_pn)
	var dv = VBoxContainer.new()
	diario_pn.add_child(dv)
	var dh = HBoxContainer.new()
	dv.add_child(dh)
	var bd = _bottone_icona("diario", "Diario", func():
		diario_aperto = not diario_aperto
		_rifai_diario(), 15, Vector2(0, 30))
	dh.add_child(bd)
	diario_box = RichTextLabel.new()
	diario_box.bbcode_enabled = true
	diario_box.scroll_active = false
	diario_box.fit_content = true
	diario_box.custom_minimum_size = Vector2(380, 0)
	diario_box.add_theme_font_size_override("normal_font_size", 15)
	diario_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dv.add_child(diario_box)
	var dx = PanelContainer.new()
	dx.custom_minimum_size.x = LARG_PANNELLO
	dx.add_theme_stylebox_override("panel", stile("pannello", 20, 14))
	h.add_child(dx)
	pannello_pg = VBoxContainer.new()
	pannello_pg.add_theme_constant_override("separation", 8)
	dx.add_child(pannello_pg)
	# fascia bassa: azioni + mano
	var pm = PanelContainer.new()
	pm.add_theme_stylebox_override("panel", stile("pannello", 20, 12))
	v.add_child(pm)
	var hm = HBoxContainer.new()
	hm.add_theme_constant_override("separation", 12)
	pm.add_child(hm)
	dock = GridContainer.new()
	dock.columns = 4
	dock.add_theme_constant_override("h_separation", 6)
	dock.add_theme_constant_override("v_separation", 6)
	hm.add_child(dock)
	var sep = ColorRect.new()
	sep.color = Color(0.2, 0.5, 0.42, 0.5)
	sep.custom_minimum_size = Vector2(2, 0)
	hm.add_child(sep)
	mano_box = HBoxContainer.new()
	mano_box.add_theme_constant_override("separation", 10)
	mano_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mano_box.alignment = BoxContainer.ALIGNMENT_CENTER
	mano_box.custom_minimum_size.y = 236
	hm.add_child(mano_box)
	# richiesta: in basso al centro della mappa
	richiesta_box = PanelContainer.new()
	richiesta_box.add_theme_stylebox_override("panel", stile("richiesta", 22, 20))
	richiesta_box.visible = false
	tavolo.add_child(richiesta_box)
	var rv = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	richiesta_box.add_child(rv)
	richiesta_testo = etichetta("", 22, GIALLO, true, 640)
	richiesta_testo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(richiesta_testo)
	richiesta_opzioni = HFlowContainer.new()
	richiesta_opzioni.custom_minimum_size.x = 640
	richiesta_opzioni.alignment = FlowContainer.ALIGNMENT_CENTER
	richiesta_opzioni.add_theme_constant_override("h_separation", 10)
	richiesta_opzioni.add_theme_constant_override("v_separation", 10)
	rv.add_child(richiesta_opzioni)
	dettaglio = PanelContainer.new()
	dettaglio.add_theme_stylebox_override("panel", stile("pannello_chiaro", 20, 20))
	dettaglio.visible = false
	tavolo.add_child(dettaglio)
	resized.connect(_posiziona)
	area_mappa.resized.connect(_posiziona)
	richiesta_box.resized.connect(_posiziona)
	call_deferred("_posiziona")
	mappa.call_deferred("adatta")

func _posiziona() -> void:
	if richiesta_box == null:
		return
	var ms: Rect2 = area_mappa.get_global_rect()
	var con_carte: bool = richiesta_opzioni.get_children().any(func(c): return c is TextureButton)
	var lw: float = clampf(ms.size.x - 60.0, 360.0, 1400.0 if con_carte else 760.0)
	richiesta_testo.custom_minimum_size.x = lw
	richiesta_opzioni.custom_minimum_size.x = lw
	richiesta_box.reset_size()
	var w = richiesta_box.get_combined_minimum_size()
	richiesta_box.position = Vector2(ms.position.x + (ms.size.x - w.x) * 0.5, ms.position.y + ms.size.y - w.y - 10)
	if dock:
		var vp := get_viewport_rect().size
		dock.columns = 6 if vp.x >= 1500 else (4 if vp.x >= 1150 else 3)
	if diario_box:
		diario_box.custom_minimum_size.x = clampf(ms.size.x * 0.42, 260.0, 440.0)

var _n_stanze := -1

func aggiorna() -> void:
	if g == null or tavolo == null:
		return
	da_pubblicare = true
	if g.stanze.size() != _n_stanze:
		_n_stanze = g.stanze.size()
		if mappa and not mappa.mossa_utente:
			mappa.call_deferred("adatta")
	if mappa:
		mappa.queue_redraw()
	if in_3d and vista3d:
		vista3d.aggiorna(g, mappa.evidenzia)
	aggiorna_barra()
	aggiorna_pannello()
	aggiorna_mano()
	mappa.queue_redraw()

func aggiorna_barra() -> void:
	for c in barra.get_children():
		c.queue_free()
	var fasi = {"preparazione": "PREPARAZIONE", "giocatori": "FASE DEI GIOCATORI", "intrusi": "FASE DEGLI INTRUSI", "evento": "FASE EVENTO", "pulizia": "PULIZIA", "fine": "FINE DELLA PARTITA"}
	var hr = HBoxContainer.new()
	hr.add_theme_constant_override("separation", 10)
	var vr = VBoxContainer.new()
	vr.add_theme_constant_override("separation", -4)
	vr.add_child(etichetta("ROUND %d" % g.round, 24, VERDE, true))
	vr.add_child(etichetta(fasi.get(g.fase, ""), 13, Color(0.6, 0.85, 0.78), true))
	hr.add_child(vr)
	hr.add_child(_tracciato_round())
	barra.add_child(hr)
	var st = VBoxContainer.new()
	st.add_theme_constant_override("separation", -2)
	var lander_txt = {"volo": "Lander: arriva al round %d" % g.lander_round, "atterrato": "Lander ATTERRATO", "distrutto": "Lander abbattuto", "partito": "Lander partito"}.get(g.lander, "")
	st.add_child(etichetta(lander_txt, 16, GIALLO))
	if g.auto_round >= 0:
		st.add_child(etichetta("AUTODISTRUZIONE al round %d" % g.auto_round, 16, ROSSO, true))
	elif g.neo():
		st.add_child(etichetta("Cervello madre: " + ("colpi %d/%d" % [g.regina_colpi, g.soglia_regina()] if g.regina_viva else "DISTRUTTO") + "   Corpi assorbiti %d" % g.assorbiti, 16, Color(1.0, 0.55, 0.45)))
	elif g.sang():
		st.add_child(etichetta("Re: " + ("vivo, colpi %d/5" % g.regina_colpi if g.regina_viva else "MORTO"), 16, Color(1.0, 0.45, 0.45)))
	else:
		st.add_child(etichetta("Regina: " + ("viva, colpi %d/5" % g.regina_colpi if g.regina_viva else "MORTA") + "   Uova %d" % g.uova, 16, Color(1.0, 0.55, 0.55)))
	barra.add_child(st)
	if g.neo():
		var sn = VBoxContainer.new()
		sn.add_theme_constant_override("separation", -2)
		var attive = []
		for a in Neoflesh.ORDINE_ABILITA:
			if g.abilita[a]:
				attive.append(Neoflesh.NOME_NEO[a])
		sn.add_child(etichetta("Cultisti vivi %d · Corpi ai round %s" % [g.cultisti_vivi(), ", ".join(g.corpi.map(func(c): return str(c))) if not g.corpi.is_empty() else "-"], 15, Color(0.95, 0.75, 0.45)))
		var la = etichetta("Abilità: " + (", ".join(attive) if not attive.is_empty() else "nessuna"), 14, Color(0.85, 0.7, 0.55))
		la.tooltip_text = "\n".join(g.D.neoflesh.abilita.filter(func(a): return g.abilita.get(a.id, false)).map(func(a): return a.nome + ": " + a.testo))
		la.mouse_filter = Control.MOUSE_FILTER_STOP
		sn.add_child(la)
		barra.add_child(sn)
	var sv = HBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	sv.add_child(etichetta("Supporto vitale", 15, Color(0.6, 0.85, 1.0)))
	for s in ["A", "B", "C"]:
		sv.add_child(_spia(s, g.supporto_attivo(s), Color(0.4, 0.85, 1.0)))
	sv.add_child(_spia("Ibernatorio", g.hib_attivo, Color(0.75, 0.6, 1.0)))
	barra.add_child(sv)
	if g.xyr:
		var lx = etichetta("Xyrian: %d in gioco · %d Tracce%s" % [g.xyriani().size(), g.tracce.size(), (" · Alleanza: " + g.pg[g.alleanza_pg].nome) if g.alleanza_pg >= 0 else ""], 15, Color(0.5, 0.8, 1.0))
		barra.add_child(lx)
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barra.add_child(sp)
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.add_child(bottone("Missione", mostra_missione, 17))
	hb.add_child(bottone("Vista 2D" if in_3d else "Vista 3D", cambia_vista, 17))
	hb.add_child(bottone("Audio: sì" if suoni.attivo else "Audio: no", func():
		suoni.attivo = not suoni.attivo
		aggiorna(), 17))
	hb.add_child(bottone("Centra", func():
		if in_3d:
			vista3d.centra()
		else:
			mappa.adatta(), 17))
	if not ospite and rete.codice != "":
		hb.add_child(bottone("STANZA " + rete.codice, mostra_stanza_rete, 17))
	if ospite:
		hb.add_child(etichetta("Online: stanza %s" % rete.codice, 16, VERDE))
	barra.add_child(hb)

# ---------- plancia del personaggio ----------

func pg_attivo_umano() -> int:
	if not attesa.is_empty() and attesa.pg >= 0 and not g.pg[attesa.pg].ia:
		return attesa.pg
	return mostra_pg

func aggiorna_pannello() -> void:
	for c in pannello_pg.get_children():
		c.queue_free()
	# schede dei personaggi
	var hs = HBoxContainer.new()
	hs.add_theme_constant_override("separation", 6)
	pannello_pg.add_child(hs)
	var lt: float = minf(70.0, (LARG_PANNELLO - 40.0 - (g.pg.size() - 1) * 6.0) / maxf(1.0, g.pg.size()))
	for p in g.pg:
		var b = Button.new()
		b.custom_minimum_size = Vector2(lt, lt * 0.8)
		b.icon = carica("res://assets/segnalini/ritratto_%s.webp" % p.get("volto", p.id))
		b.expand_icon = true
		b.tooltip_text = p.nome
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(p.colore).darkened(0.7)
		sb.border_color = Color(p.colore) if p.i != mostra_pg else Color.WHITE
		sb.set_border_width_all(3 if p.i == mostra_pg else 1)
		sb.set_content_margin_all(2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		if p.stato != "attivo":
			b.modulate = Color(0.45, 0.45, 0.45)
		if not attesa.is_empty() and attesa.pg == p.i:
			sb.shadow_color = Color(1, 0.85, 0.3, 0.7)
			sb.shadow_size = 6
		var ii: int = p.i
		b.pressed.connect(func(): mostra_pg = ii; aggiorna())
		hs.add_child(b)
	var p: Dictionary = g.pg[mostra_pg]
	var stati = {"attivo": "", "morto": "MORTO", "lander": "sul Lander", "fuggito": "FUGGITO", "ibernato": "IBERNATO"}
	# intestazione: ritratto grande + nome
	var hi = HBoxContainer.new()
	hi.add_theme_constant_override("separation", 10)
	pannello_pg.add_child(hi)
	var rt = TextureRect.new()
	rt.texture = carica("res://assets/segnalini/ritratto_%s.webp" % p.get("volto", p.id))
	rt.custom_minimum_size = Vector2(84, 84)
	rt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	hi.add_child(rt)
	var vi = VBoxContainer.new()
	vi.add_theme_constant_override("separation", 0)
	vi.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hi.add_child(vi)
	var nome_l = etichetta(p.nome.to_upper(), 24, Color(p.colore).lightened(0.25), true, 270)
	vi.add_child(nome_l)
	vi.add_child(etichetta("Giocatore %d  ·  grado %d  ·  %s" % [p.numero, p.rango, "computer" if p.ia else ("telefono" if p.get("remoto", false) else "umano")], 15, Color(0.65, 0.78, 0.76)))
	if stati[p.stato] != "":
		vi.add_child(etichetta(stati[p.stato], 18, ROSSO if p.stato == "morto" else GIALLO, true))
	else:
		vi.add_child(etichetta("in " + g.nome_stanza(p.pos), 15, Color(0.8, 0.9, 0.88)))
	# salute e ossigeno
	pannello_pg.add_child(_sezione("SALUTE"))
	pannello_pg.add_child(_barra_salute(p))
	var ho = HBoxContainer.new()
	ho.add_theme_constant_override("separation", 10)
	ho.add_child(etichetta("OSSIGENO", 14, Color(0.5, 0.85, 1.0), true))
	ho.add_child(_pip_ossigeno(p))
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ho.add_child(sp)
	ho.add_child(etichetta("Mazzo %d · Scarti %d" % [p.mazzo.size(), p.scarti.size()], 14, Color(0.6, 0.72, 0.72)))
	pannello_pg.add_child(ho)
	var extra = []
	if p.larva and mano_visibile(p):
		extra.append("LARVA!")
	if p.dati:
		extra.append("Dati")
	if p.get("connessione", false):
		extra.append("Connessione")
	if p.get("tessuti", 0) > 0:
		extra.append("Tessuti %d" % p.tessuti)
	if p.id == "uav_operator":
		extra.append("UAV in " + g.nome_stanza(g.uav.pos) if not g.uav.is_empty() else "UAV distrutto")
	if p.uova > 0:
		extra.append("Uova %d" % p.uova)
	if not extra.is_empty():
		pannello_pg.add_child(etichetta("  ·  ".join(extra), 16, GIALLO, false, LARG_PANNELLO - 40))
	# equipaggiamento
	pannello_pg.add_child(_sezione("EQUIPAGGIAMENTO"))
	var eq = HFlowContainer.new()
	eq.add_theme_constant_override("h_separation", 6)
	eq.add_theme_constant_override("v_separation", 6)
	pannello_pg.add_child(eq)
	for o in g.tutti_oggetti(p):
		eq.add_child(_miniatura_oggetto(o, p))
	var cin = HBoxContainer.new()
	cin.add_theme_constant_override("separation", 4)
	cin.add_child(etichetta("CINTURA", 14, Color(0.45, 0.85, 0.72), true))
	for gt in p.cintura:
		cin.add_child(_icona_gettone(gt))
	pannello_pg.add_child(cin)
	if not p.ferite.is_empty():
		pannello_pg.add_child(_sezione("FERITE GRAVI"))
		var fe = HFlowContainer.new()
		fe.add_theme_constant_override("h_separation", 6)
		for f in p.ferite:
			fe.add_child(_miniatura_carta(f.img, f.nome, f.testo, Vector2(62, 90)))
		pannello_pg.add_child(fe)
	if not p.get("sangue", []).is_empty() or p.get("emicranie", false):
		pannello_pg.add_child(_sezione("SANGUE CONTAMINATO" if not p.sangue.is_empty() else "EMICRANIE"))
		var fs = HFlowContainer.new()
		fs.add_theme_constant_override("h_separation", 6)
		for k in p.sangue.size():
			var sc: Dictionary = p.sangue[k]
			var m = _miniatura_carta(sc.img, sc.nome + (" (attivo)" if k == 0 else " (inattivo)"), sc.testo + ("\nUna volta per Round: è un'Azione e costa 1 carta." if k == 0 else ""), Vector2(62, 90))
			if k > 0 or p.get("sangue_usato", false):
				m.modulate = Color(0.55, 0.55, 0.55)
			fs.add_child(m)
		if p.get("emicranie", false):
			fs.add_child(etichetta("Emicranie: Sparo e Raffica costano 1 carta in più.", 14, Color(1.0, 0.6, 0.5), true))
		pannello_pg.add_child(fs)
	if p.get("stato_xyr", "") != "" or g.alleanza_pg == p.i:
		pannello_pg.add_child(_sezione("XYRIAN"))
		var fx = HFlowContainer.new()
		fx.add_theme_constant_override("h_separation", 6)
		if p.get("stato_xyr", "") != "":
			var sc: Dictionary = p.stato_xyr_carta
			fx.add_child(_miniatura_carta(sc.img, sc.nome, sc.testo, Vector2(62, 90)))
		if g.alleanza_pg == p.i:
			fx.add_child(_miniatura_carta(g.D.xyrian.alleanza_img, "Alleanza", "Non puoi usare le tue Armi contro gli Xyrian. Nella parte «Altri Xyrian» delle Attivazioni gli Xyrian ti ignorano. In una Stanza con uno Xyrian puoi scartare 1 carta e 1 Oggetto per risolvere 1 Attivazione Xyrian: ti ignorano del tutto.", Vector2(62, 90)))
		pannello_pg.add_child(fx)
	if mano_visibile(p) and g.modo != "coop" and not p.obiettivi.is_empty():
		pannello_pg.add_child(_sezione("OBIETTIVI"))
		var hob = HBoxContainer.new()
		hob.add_theme_constant_override("separation", 6)
		for k in p.obiettivi.size():
			var o: Dictionary = p.obiettivi[k]
			var m = _miniatura_carta(o.img, o.nome, o.testo, Vector2(70, 100))
			if p.scelto >= 0 and p.scelto != k:
				m.modulate = Color(0.35, 0.35, 0.35)
			hob.add_child(m)
		if attesa.get("tipo", "") == "azione" and attesa.pg == mostra_pg and decide_qui(mostra_pg) and p.scelto < 0:
			var vb = VBoxContainer.new()
			for k in 2:
				var kk = k
				vb.add_child(bottone("Tieni: " + p.obiettivi[k].nome, func(): _rispondi({"tipo": "obiettivo", "k": kk}), 14))
			hob.add_child(vb)
		pannello_pg.add_child(hob)

func _barra_salute(p: Dictionary) -> Control:
	var c = Control.new()
	var lw: float = LARG_PANNELLO - 44.0
	c.custom_minimum_size = Vector2(lw, 34)
	var cols = [Color(0.25, 0.8, 0.45), Color(0.95, 0.75, 0.2), Color(0.92, 0.28, 0.28)]
	c.draw.connect(func():
		var w: float = (lw - 9 * 4) / 10.0
		for k in 10:
			var sez = mini(int(k / 3), 2)
			var col: Color = cols[sez]
			var x: float = k * (w + 4)
			var r := Rect2(x, 4, w, 24)
			if g.coperta(p, k):
				c.draw_rect(r, Color(0.12, 0.12, 0.13))
				c.draw_line(r.position, r.end, Color(0.6, 0.2, 0.2), 2.0)
				c.draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), Color(0.6, 0.2, 0.2), 2.0)
			elif k < p.salute:
				c.draw_rect(r, col.darkened(0.78))
			else:
				c.draw_rect(r, col.darkened(0.15))
			c.draw_rect(r, Color(0, 0, 0, 0.5), false, 1.0)
			if k == p.salute:
				c.draw_rect(Rect2(x - 2, 1, w + 4, 30), Color.WHITE, false, 3.0)
		)
	return c

func _icona_gettone(gt) -> Control:
	var nomi = {"M": "munizioni", "O": "ossigeno", "K": "medikit", "G": "granata"}
	var tr = TextureRect.new()
	tr.custom_minimum_size = Vector2(38, 38)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if gt != null:
		var n: String = nomi[gt.t]
		if gt.t == "M" and gt.get("v", 2) == 1:
			n = "munizioni_mezze"
		tr.texture = carica("res://assets/segnalini/%s.webp" % n)
		tr.tooltip_text = {"M": "Munizioni", "O": "Ossigeno", "K": "Medikit", "G": "Granata"}[gt.t]
	else:
		tr.modulate = Color(1, 1, 1, 0.12)
		tr.texture = carica("res://assets/segnalini/sicurezza.webp")
	return tr

func _miniatura_oggetto(o: Dictionary, p: Dictionary) -> Control:
	var orizz: bool = o.tipo == "pesante"
	var dimv = Vector2(162, 111) if orizz else Vector2(76, 111)
	var m = _miniatura_carta(o.img, o.nome, o.testo, dimv, orizz)
	var info = []
	var mu: int = g.munizioni_arma(p, o)
	if "distanza" in o.tratti and mu < 90:
		info.append("Munizioni %d" % mu)
	if o.guasto:
		info.append("GUASTO")
	if not info.is_empty():
		var pn = PanelContainer.new()
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.75)
		sb.set_content_margin_all(3)
		pn.add_theme_stylebox_override("panel", sb)
		pn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l = etichetta(" ".join(info), 13, GIALLO if not o.guasto else ROSSO, true)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pn.add_child(l)
		pn.position = Vector2(2, dimv.y - 26)
		m.add_child(pn)
	return m

# ---------- azioni e mano ----------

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
	aggiorna_dock()
	for c in mano_box.get_children():
		c.queue_free()
	var i = pg_attivo_umano()
	var p: Dictionary = g.pg[i]
	if not mano_visibile(p):
		var dove = " (è sul telefono)" if p.get("remoto", false) and not ospite else ""
		mano_box.add_child(etichetta("La mano di %s è nascosta%s." % [p.nome, dove], 20, Color(0.6, 0.7, 0.7)))
		return
	var tipo: String = attesa.get("tipo", "")
	var in_turno: bool = tipo == "azione" and attesa.pg == i
	var in_scelta: bool = tipo == "carte" and attesa.pg == i
	var filtro: Array = attesa.dati.get("filtro", []) if in_scelta else []
	# le carte si restringono per stare tutte nella fascia della mano (niente barre di scorrimento)
	var vp := get_viewport_rect().size
	var larg_dock: float = dock.columns * 98.0 + 30.0
	var libero: float = vp.x - larg_dock - 60.0 - (170.0 if in_scelta else 0.0)
	var n_carte: int = maxi(1, p.mano.size())
	var alt_max: float = clampf(vp.y * 0.25, 150.0, 250.0)
	var larg: float = clampf((libero - (n_carte - 1) * 10.0) / n_carte, 80.0, alt_max * 0.734)
	for j in p.mano.size():
		var c: Dictionary = p.mano[j]
		mano_box.add_child(_carta_mano(c, j, in_turno, in_scelta, j in filtro, larg))
	if in_scelta:
		var n: int = attesa.dati.get("n", 1)
		var mn: int = attesa.dati.get("min", n)
		var ok = bottone("Conferma (%d)" % carte_scelte.size(), func(): _rispondi(carte_scelte.duplicate()), 18)
		ok.disabled = carte_scelte.size() < mn or carte_scelte.size() > n
		mano_box.add_child(ok)

func _carta_mano(c: Dictionary, j: int, in_turno: bool, in_scelta: bool, selezionabile: bool, larg := 160.0) -> Control:
	var box = Control.new()
	box.custom_minimum_size = Vector2(larg, larg / 0.734)
	var b = TextureButton.new()
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.texture_normal = carica("res://assets/carte/%s.webp" % c.img)
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.tooltip_text = c.get("nome", "Contaminazione") + "\n" + c.get("testo", "Non si può scartare per pagare.")
	box.add_child(b)
	var giocabile: bool = in_turno and g.carta_giocabile(pg_attivo_umano(), c)
	var cornice := func(col: Color):
		var r = ReferenceRect.new()
		r.border_color = col
		r.border_width = 3.0
		r.editor_only = false
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(r)
	if in_scelta:
		if not selezionabile:
			box.modulate = Color(0.4, 0.4, 0.4)
		elif j in carte_scelte:
			cornice.call(GIALLO)
			box.position.y = -12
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
			box.modulate = Color(0.5, 0.5, 0.5)
		else:
			cornice.call(Color(0.4, 1.0, 0.8, 0.8))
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
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	dettaglio.add_child(v)
	var tr = TextureRect.new()
	tr.texture = carica("res://assets/carte/%s.webp" % img)
	var vp := get_viewport_rect().size
	var orizz: bool = tr.texture != null and tr.texture.get_width() > tr.texture.get_height()
	var h: float = minf(vp.y * 0.7, 620.0)
	tr.custom_minimum_size = Vector2(h * (1.46 if orizz else 0.734), h * (0.68 if orizz else 1.0))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	v.add_child(tr)
	if tr.texture == null:
		v.add_child(etichetta(nome.to_upper(), 26, GIALLO, true, 420))
		v.add_child(etichetta(testo, 20, TESTO, false, 420))
	var c2 = CenterContainer.new()
	c2.add_child(bottone("Chiudi", func(): dettaglio.visible = false, 18))
	v.add_child(c2)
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
	req_id += 1
	attesa = {"pg": i, "tipo": tipo, "dati": d, "id": str(req_id)}
	carte_scelte = []
	if g.pg[i].get("remoto", false) and not ospite:
		_attesa_remota(i)
		return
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
			var con_img: int = d.opzioni.filter(func(o): return o.get("img", "") != "").size()
			for o in d.opzioni:
				if o.get("img", "") != "":
					# le carte sono il comando: si clicca la carta
					var tx: Texture2D = carica("res://assets/carte/%s.webp" % o.img)
					var tb = TextureButton.new()
					tb.texture_normal = tx
					tb.ignore_texture_size = true
					tb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
					var orizz: bool = tx != null and tx.get_width() > tx.get_height()
					var hh: float = 230.0 if con_img <= 3 else (190.0 if con_img <= 5 else 150.0)
					tb.custom_minimum_size = Vector2(hh * (1.46 if orizz else 0.734), hh)
					tb.tooltip_text = o.testo
					tb.pressed.connect(func(): _rispondi(o.id))
					tb.mouse_entered.connect(func(): tb.modulate = Color(1.15, 1.15, 1.15))
					tb.mouse_exited.connect(func(): tb.modulate = Color(1, 1, 1))
					richiesta_opzioni.add_child(tb)
					continue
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
	if ospite:
		if attesa.is_empty():
			return
		ospite_req = attesa.id
		rete.atto(ospite_slot, "r", JSON.stringify({"id": attesa.id, "v": v}))
		attesa = {}
		mappa.evidenzia = {}
		richiesta_box.visible = false
		aggiorna()
		return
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
	var col = {"pericolo": "#ff8a7a", "morte": "#ff4d5a", "intruso": "#9df5c8", "uccisione": "#ffe27a", "fase": "#5ff0c0", "evento": "#ffb347", "fuga": "#8fd0ff", "dado": "#c8c8ff", "esplora": "#b0ffb0"}.get(k, "#d8ecea")
	diario_righe.append([t, col])
	if diario_righe.size() > 300:
		diario_righe = diario_righe.slice(diario_righe.size() - 300)
	_rifai_diario()

# ---------- barra superiore ----------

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
			for a in args:
				if a == "coop":
					modo_avvio = "coop"
					aggiorna_avvio()
				if a.begins_with("pers="):
					scelte_avvio = []
					for id in a.substr(5).split(","):
						scelte_avvio.append({"id": id, "ia": scelte_avvio.size() > 0, "origine": "captain" if id == "contractor" else "consultant"})
					aggiorna_avvio()
		"tavolo", "partita":
			scelte_avvio = [{"id": "recon", "ia": quale == "partita"}, {"id": "officer", "ia": true}, {"id": "heavy_gun_operator", "ia": true}]
			for a in args:
				if a.begins_with("pers="):
					scelte_avvio = []
					for id in a.substr(5).split(","):
						scelte_avvio.append({"id": id, "ia": scelte_avvio.size() > 0 or quale == "partita", "origine": "captain" if id == "contractor" else "consultant"})
			for a in args:
				if a.begins_with("razza="):
					razza_avvio = a.substr(6)
				if a == "xyrian":
					xyr_avvio = true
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
					var risp = g.ia.decidi(g, attesa.pg, attesa.tipo, attesa.dati) if attesa.tipo != "azione" else await g.ia.scegli_azione(g, attesa.pg, attesa.dati.opzioni)
					_rispondi(risp)
	for a in args:
		if a == "vista=3d":
			cambia_vista()
	for a in args:
		if a.begins_with("vicino=") and vista3d:
			var c = a.substr(7).split(",")
			vista3d.bersaglio = vista3d.centro(Mappa.ATTERRAGGIO).lerp(vista3d.centro(g.pg[0].pos), 0.5)
			vista3d.dist = float(c[0])
			vista3d.pitch = deg_to_rad(float(c[1]))
			vista3d.yaw = deg_to_rad(float(c[2])) if c.size() > 2 else 0.0
			vista3d.toccata = true
			vista3d.aggiorna_camera()
		if a.begins_with("cam=") and vista3d:
			var c = a.substr(4).split(",")
			vista3d.bersaglio = Vector3(float(c[0]), 0, float(c[1]))
			vista3d.dist = float(c[2])
			vista3d.pitch = deg_to_rad(float(c[3]))
			vista3d.yaw = deg_to_rad(float(c[4])) if c.size() > 4 else 0.0
			vista3d.aggiorna_camera()
	await _prova_effetti(args, foto)
	for k in 30:
		await get_tree().process_frame
	if mappa:
		print("MAPPA ", mappa.size, " zoom ", mappa.zoom, " off ", mappa.offset, " stanze ", g.stanze.size())
	if foto != "":
		get_viewport().get_texture().get_image().save_png(foto)
		get_tree().quit()

## prova degli effetti grafici: fx=sparo|raffica|ferita|attacco|granata|muovi, dopo=secondi
func _prova_effetti(args: Array, foto := "") -> void:
	var tipo := ""
	var dopo := 0.15
	for a in args:
		if a.begins_with("fx="):
			tipo = a.substr(3)
		if a.begins_with("dopo="):
			dopo = float(a.substr(5))
	if tipo == "" or g == null:
		return
	var p: Dictionary = g.pg[0]
	var s: String = p.pos
	if tipo != "aria":
		g.metti_fuoco(s)
	g.supporto.A = not args.has("senza_aria")
	var x = await g.piazza_intruso("adulto", s, false, false)
	var k := ""
	for kk in g.corridoi_di(s):
		k = kk
		if g.stanze.has(g.altro_capo(kk, s)):
			break
	if k != "":
		g.piazza_intruso("adulto", k, true, false)
	g.cambiato.emit()
	for a in args:
		if a.begins_with("zoom2d="):
			mappa.zoom = float(a.substr(7))
			mappa.offset = mappa.size * 0.5 - Mappa.centro(s) * mappa.zoom
			mappa.mossa_utente = true
	for j in 40:
		await get_tree().process_frame
	match tipo:
		"sparo":
			g.fx.emit("sparo", {"pg": 0, "arma": "assault_rifle", "bersaglio": x.id, "dove": s})
		"raffica":
			g.fx.emit("raffica", {"pg": 0, "arma": "assault_rifle", "corr": k, "dove": s})
		"granata":
			g.fx.emit("granata", {"pg": 0, "corr": k, "dove": s})
		"ferita", "attacco":
			g.fx.emit(tipo, {"pg": 0, "id": x.id, "t": "adulto", "n": 2, "dove": s})
		"rumore":
			g.fx.emit("rumore", {"pg": 0, "v": g.corridoi[k].rumore if k != "" else 2, "dove": s, "corridoi": [k] if k != "" else []})
		"pericolo":
			g.fx.emit("rumore", {"pg": 0, "v": "P", "dove": s, "corridoi": []})
		"segnale":
			g.fx.emit("segnale", {"corr": k, "dove": k})
		"morte":
			g.rimuovi_intruso(x)
			g.cambiato.emit()
		"muovi":
			var dest: String = g.altro_capo(k, s)
			if g.stanze.has(dest):
				p.pos = dest
				g.cambiato.emit()
	for a in args:
		if a.begins_with("zoom2d="):
			mappa.zoom = float(a.substr(7))
			mappa.offset = mappa.size * 0.5 - Mappa.centro(s) * mappa.zoom
			mappa.mossa_utente = true
	await get_tree().create_timer(dopo).timeout
	if foto != "":
		get_viewport().get_texture().get_image().save_png(foto)
		get_tree().quit()

# =====================================================================
#  Rete: giocatori online (telefono o altro schermo)
# =====================================================================

## questo schermo può decidere per il personaggio i?
func decide_qui(i: int) -> bool:
	if g == null or i < 0 or i >= g.pg.size():
		return false
	if ospite:
		return i == ospite_slot
	return not g.pg[i].ia and not g.pg[i].get("remoto", false)

## le carte in mano e gli obiettivi di p si possono mostrare su questo schermo?
func mano_visibile(p: Dictionary) -> bool:
	if g.finita_partita:
		return true
	if ospite:
		return p.i == ospite_slot
	return not p.ia and not p.get("remoto", false)

func _process(d: float) -> void:
	if g != null and tavolo != null:
		_regia_process(d)
	t_pubblica -= d
	if carta_box and carta_box.visible:
		carta_t -= d
		if carta_t <= 0.0:
			carta_box.visible = false
	if da_pubblicare and t_pubblica <= 0.0 and not ospite and g != null and rete.codice != "":
		da_pubblicare = false
		t_pubblica = 0.3
		pubblica()

func remoti() -> Array:
	var l = []
	for p in g.pg:
		if p.get("remoto", false):
			l.append(p.i)
	return l

## manda a Firebase quello che serve agli schermi dei giocatori online
func pubblica() -> void:
	var req = {}
	if not attesa.is_empty() and g.pg[attesa.pg].get("remoto", false):
		req = {"id": attesa.id, "p": attesa.pg, "tipo": attesa.tipo, "dati": attesa.dati}
		if attesa.tipo == "azione":
			var gioc = []
			var p: Dictionary = g.pg[attesa.pg]
			for j in p.mano.size():
				if g.carta_giocabile(attesa.pg, p.mano[j]):
					gioc.append(j)
			req.giocabili = gioc
			req.scegli_obiettivo = g.modo != "coop" and p.scelto < 0
	rete.stato({"fase": "gioco", "remoti": remoti(), "S": g.stato_vista(), "req": req})

func _attesa_remota(i: int) -> void:
	for c in richiesta_opzioni.get_children():
		c.queue_free()
	mappa.evidenzia = {}
	if attesa.get("tipo", "") == "opzione":
		for o in attesa.dati.opzioni:
			if o.get("stanza", "") != "":
				mappa.evidenzia[o.stanza] = true
			if o.get("corr", "") != "":
				mappa.evidenzia[o.corr] = true
	var p: Dictionary = g.pg[i]
	if not rete.web:
		richiesta_testo.text = "%s gioca da un altro schermo, ma la rete c'è solo nella versione web." % p.nome
	elif posti.has(i):
		richiesta_testo.text = "Tocca a %s: decide %s dal suo schermo." % [p.nome, posti[i]]
	else:
		richiesta_testo.text = "%s aspetta il suo giocatore: inquadra il QR con il telefono." % p.nome
		richiesta_opzioni.add_child(bottone("Mostra il QR", mostra_stanza_rete, 18))
	richiesta_box.visible = true
	aggiorna()
	call_deferred("_posiziona")

func _evento_rete(e: Dictionary) -> void:
	match str(e.get("e", "")):
		"stanza":
			da_pubblicare = true
			aggiorna()
			if g != null and not posti.size() and remoti().size() > 0:
				mostra_stanza_rete()
		"posto":
			var s: int = int(e.get("s", -1))
			posti[s] = str(e.get("nome", "")) if str(e.get("nome", "")) != "" else "un giocatore"
			if g != null and s >= 0 and s < g.pg.size():
				g.info("%s è entrato nella partita come %s." % [posti[s], g.pg[s].nome])
				if not attesa.is_empty() and attesa.pg == s:
					_attesa_remota(s)
			da_pubblicare = true
		"via":
			posti.erase(int(e.get("s", -1)))
		"atto":
			if ospite or g == null:
				return
			var s: int = int(e.get("s", -1))
			if str(e.get("k", "")) != "r" or attesa.is_empty() or attesa.pg != s:
				return
			var v = JSON.parse_string(str(e.get("v", "")))
			if v is Dictionary and str(v.get("id", "")) == attesa.id:
				_rispondi(Regole.interi(v.get("v")))
		"seduto":
			ospite = true
			ospite_slot = int(e.get("slot", -1))
		"errore_stanza":
			if entra_box:
				var l = entra_box.find_child("esito", true, false) as Label
				if l:
					l.text = str(e.get("msg", ""))
		"cacciato":
			if entra_box == null:
				get_tree().reload_current_scene()
		"gioco":
			if ospite:
				var d = JSON.parse_string(str(e.get("d", "")))
				if d is Dictionary:
					_vista_ospite(d)

# ---------- schermo dell'ospite ----------

func crea_entra() -> void:
	entra_box = Control.new()
	entra_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(entra_box)
	var img = TextureRect.new()
	img.texture = carica("res://assets/segnalini/copertina_it.webp")
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.modulate = Color(0.35, 0.45, 0.45)
	entra_box.add_child(img)
	var cc = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	entra_box.add_child(cc)
	var pn = PanelContainer.new()
	cc.add_child(pn)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pn.add_child(v)
	var codice: String = str(par.get("s", "")).to_upper()
	v.add_child(etichetta("NEMESIS - PARTITA ONLINE", 40, VERDE, true))
	v.add_child(etichetta("Stanza %s" % codice, 26, GIALLO, true))
	v.add_child(etichetta("Il tuo nome:", 20))
	var nome = LineEdit.new()
	nome.custom_minimum_size = Vector2(420, 54)
	nome.add_theme_font_size_override("font_size", 24)
	nome.text = rete.carica("nemesis_nome")
	nome.max_length = 20
	if par.has("nome"):
		nome.text = str(par.nome)
	v.add_child(nome)
	var esito = etichetta("", 19, ROSSO, false, 520)
	esito.name = "esito"
	v.add_child(esito)
	var b = bottone("ENTRA", func():
		var n = nome.text.strip_edges()
		if n == "":
			n = "Marine"
		rete.salva("nemesis_nome", n)
		esito.text = "Mi collego..."
		esito.add_theme_color_override("font_color", TESTO)
		rete.entra(codice, n, -1), 28)
	b.custom_minimum_size.y = 60
	v.add_child(b)
	if par.has("nome"):
		b.call_deferred("emit_signal", "pressed")

func _vista_ospite(d: Dictionary) -> void:
	if g == null:
		g = Gioco.new(dati)
		g.ia = IA.new()
		g.carica_vista(d.get("S", {}))
		if entra_box:
			entra_box.queue_free()
			entra_box = null
		crea_tavolo()
		mostra_pg = ospite_slot
	else:
		g.carica_vista(d.get("S", {}))
	# diario
	diario_righe = []
	for r in g.diario:
		_su_messaggio(r.t, r.k)
	# richiesta per questo giocatore
	var req = Regole.interi(d.get("req", {}))
	if req is Dictionary and not req.is_empty() and int(req.p) == ospite_slot and str(req.id) != ospite_req:
		if attesa.get("id", "") != str(req.id):
			attesa = {"pg": ospite_slot, "tipo": req.tipo, "dati": req.dati, "id": str(req.id)}
			carte_scelte = []
			_mostra_richiesta_ospite()
	elif not (req is Dictionary and not req.is_empty() and int(req.p) == ospite_slot):
		if not attesa.is_empty():
			attesa = {}
			richiesta_box.visible = false
		var chi = ""
		if req is Dictionary and not req.is_empty():
			chi = g.pg[int(req.p)].nome
		richiesta_testo.text = ("Tocca a %s." % chi) if chi != "" else ""
		richiesta_box.visible = chi != ""
		call_deferred("_posiziona")
	aggiorna()
	if g.finita_partita and not ospite_fine and not g.esito.is_empty():
		ospite_fine = true
		_su_fine(g.esito)

## mostra la richiesta come farebbe il tavolo (senza cambiare attesa)
func _mostra_richiesta_ospite() -> void:
	var a = attesa
	_su_richiesta_vista(a.pg, a.tipo, a.dati)

func _su_richiesta_vista(i: int, tipo: String, d: Dictionary) -> void:
	var salva = attesa
	_su_richiesta(i, tipo, d)
	attesa = salva

# ---------- stanza e QR ----------

func mostra_stanza_rete() -> void:
	if stanza_box and is_instance_valid(stanza_box):
		stanza_box.queue_free()
		stanza_box = null
		return
	if tavolo == null or rete.codice == "":
		return
	stanza_box = PanelContainer.new()
	tavolo.add_child(stanza_box)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	stanza_box.add_child(v)
	v.add_child(etichetta("STANZA " + rete.codice, 36, VERDE, true))
	v.add_child(etichetta("Inquadra il QR con il telefono: scegli il tuo personaggio e decidi da lì (la mappa resta su questo schermo).", 19, TESTO, false, 560))
	var qr = Qr.new()
	qr.bit = rete.qr(rete.url_tel)
	qr.custom_minimum_size = Vector2(300, 300)
	var c1 = CenterContainer.new()
	c1.add_child(qr)
	v.add_child(c1)
	v.add_child(etichetta("Chi gioca da casa apre questo link (vede tutta la mappa):", 18, GIALLO, false, 560))
	v.add_child(etichetta(rete.url_casa, 16, TESTO, false, 560))
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.add_child(bottone("Copia il link", func(): rete.copia(rete.url_casa), 18))
	h.add_child(bottone("Chiudi", mostra_stanza_rete, 18))
	v.add_child(h)
	var elenco = ""
	for i in remoti():
		elenco += "%s: %s\n" % [g.pg[i].nome, posti.get(i, "libero")]
	v.add_child(etichetta(elenco.strip_edges(), 18, Color(0.7, 0.9, 0.85), false, 560))
	stanza_box.reset_size()
	stanza_box.position = (size - stanza_box.get_combined_minimum_size()) * 0.5

# =====================================================================
#  Vista 3D
# =====================================================================

func cambia_vista() -> void:
	in_3d = not in_3d
	if in_3d and vista3d == null:
		var sv = SubViewport.new()
		sv.msaa_3d = Viewport.MSAA_2X
		sv.handle_input_locally = false
		cont3d.add_child(sv)
		vista3d = Vista3D.new()
		sv.add_child(vista3d)
		vista3d.cliccato.connect(_su_clic_mappa)
		cont3d.gui_input.connect(func(e):
			if vista3d.ingresso(e):
				cont3d.accept_event())
	mappa.visible = not in_3d
	cont3d.visible = in_3d
	aggiorna()
	call_deferred("_posiziona")

func stile(nome: String, m := 20, cm := 16) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load("res://assets/ui/%s.png" % nome)
	s.texture_margin_left = m
	s.texture_margin_right = m
	s.texture_margin_top = m
	s.texture_margin_bottom = m
	s.content_margin_left = cm
	s.content_margin_right = cm
	s.content_margin_top = cm * 0.75
	s.content_margin_bottom = cm * 0.75
	return s

var dock: GridContainer

var diario_righe: Array = []

var diario_aperto = false

var diario_pn: PanelContainer

var area_mappa: Control

var LARG_PANNELLO := 400.0

func _bottone_icona(icona: String, testo: String, f: Callable, dim := 16, minimo := Vector2(0, 0)) -> Button:
	var b = Button.new()
	b.text = testo
	b.icon = load("res://assets/ui/az_%s.png" % icona)
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 22)
	b.add_theme_font_size_override("font_size", dim)
	b.custom_minimum_size = minimo
	b.pressed.connect(f)
	return b

func _rifai_diario() -> void:
	if diario_box == null:
		return
	diario_box.clear()
	var n: int = 18 if diario_aperto else 4
	var da: int = maxi(0, diario_righe.size() - n)
	for k in range(da, diario_righe.size()):
		var r: Array = diario_righe[k]
		var vecchia: bool = k < diario_righe.size() - 2 and not diario_aperto
		diario_box.append_text("[color=%s]%s[/color]\n" % [r[1] + ("aa" if vecchia else ""), r[0]])

func _tracciato_round() -> Control:
	var c = Control.new()
	c.custom_minimum_size = Vector2(14 * 24 + 8, 34)
	c.draw.connect(func():
		for k in 14:
			var n: int = k + 1
			var r := Rect2(k * 24, 4, 21, 26)
			var col := Color(0.08, 0.2, 0.19)
			if n < g.round:
				col = Color(0.12, 0.3, 0.27)
			if n == g.round:
				col = Color(0.25, 0.85, 0.65)
			c.draw_rect(r, col)
			c.draw_rect(r, Color(0.3, 0.7, 0.6, 0.6), false, 1.0)
			var tc := Color(0.02, 0.06, 0.06) if n == g.round else Color(0.6, 0.8, 0.75)
			var s := str(n)
			var sz := font_t.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
			c.draw_string(font_t, Vector2(k * 24 + 10.5 - sz.x * 0.5, 22), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tc)
			# Lander: triangolo giallo sopra la casella
			if g.lander == "volo" and n == g.lander_round:
				c.draw_colored_polygon(PackedVector2Array([Vector2(k * 24 + 10.5, 0), Vector2(k * 24 + 4, 8), Vector2(k * 24 + 17, 8)]), GIALLO)
				c.draw_rect(Rect2(k * 24, 4, 21, 26), GIALLO, false, 2.0)
			if g.auto_round >= 0 and n == g.auto_round:
				c.draw_rect(Rect2(k * 24 - 1, 3, 23, 28), ROSSO, false, 3.0))
	return c

func _spia(testo: String, acceso: bool, col: Color) -> Control:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	var led = Control.new()
	led.custom_minimum_size = Vector2(14, 14)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	led.draw.connect(func():
		led.draw_circle(Vector2(7, 7), 6.5, col if acceso else Color(0.12, 0.16, 0.17))
		led.draw_arc(Vector2(7, 7), 6.5, 0, TAU, 16, col.darkened(0.2) if acceso else Color(0.3, 0.38, 0.38), 1.5))
	h.add_child(led)
	h.add_child(etichetta(testo, 16, TESTO if acceso else Color(0.5, 0.6, 0.6)))
	return h

func _sezione(t: String) -> Control:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l = etichetta(t, 14, Color(0.45, 0.85, 0.72), true)
	h.add_child(l)
	var r = ColorRect.new()
	r.color = Color(0.2, 0.5, 0.42, 0.5)
	r.custom_minimum_size = Vector2(0, 1)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(r)
	return h

func _pip_ossigeno(p: Dictionary) -> Control:
	var c = Control.new()
	c.custom_minimum_size = Vector2(7 * 18, 18)
	c.draw.connect(func():
		for k in 7:
			var pieno: bool = k < p.oss
			var col := Color(0.35, 0.8, 1.0) if pieno else Color(0.1, 0.16, 0.2)
			if p.soffoca:
				col = ROSSO if pieno else Color(0.25, 0.08, 0.08)
			c.draw_circle(Vector2(k * 18 + 8, 9), 7, col)
			c.draw_arc(Vector2(k * 18 + 8, 9), 7, 0, TAU, 16, Color(0.4, 0.7, 0.85, 0.7), 1.2))
	return c

const ICONE_AZIONI := {"sang_usa": "altro", "xyr_oggetto": "oggetto", "xyr_alleanza": "scambio", "xyr_comanda": "robot", "xyr_libera": "muovi","muovi": "muovi", "cauto": "cauto", "sicurezza": "sicurezza", "sparo": "sparo", "raffica": "raffica",
	"corpo": "corpo", "oggetto": "oggetto", "robot": "robot", "scambio": "scambio", "tattico": "tattico", "stanza": "stanza", "passa": "passa"}

const NOMI_AZIONI := {"sang_usa": "Sangue", "xyr_oggetto": "Oggetto Xyrian", "xyr_alleanza": "Alleanza", "xyr_comanda": "Guida Xyrian", "xyr_libera": "Liberati","muovi": "Muoviti", "cauto": "Con cautela", "sicurezza": "Sicurezza", "sparo": "Sparo", "raffica": "Raffica",
	"corpo": "Corpo a corpo", "oggetto": "Oggetto", "robot": "Robot", "scambio": "Scambia", "tattico": "Tattico", "stanza": "Usa stanza", "passa": "Passa"}

func aggiorna_dock() -> void:
	for c in dock.get_children():
		c.queue_free()
	var i = pg_attivo_umano()
	var mio: bool = attesa.get("tipo", "") == "azione" and attesa.pg == i and decide_qui(i)
	var opz: Array = attesa.dati.opzioni if mio else g.azioni_base.map(func(a): return {"id": a.id, "testo": a.testo, "costo": a.costo, "ok": false})
	for a in opz:
		var b = Button.new()
		b.custom_minimum_size = Vector2(92, 66)
		b.tooltip_text = a.testo + ("" if a.costo == 0 else "  -  costa %d carta%s" % [a.costo, "" if a.costo == 1 else "e"])
		b.disabled = not (mio and a.ok)
		var vb = VBoxContainer.new()
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.set_anchors_preset(Control.PRESET_FULL_RECT)
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_theme_constant_override("separation", 1)
		b.add_child(vb)
		var ic = TextureRect.new()
		ic.texture = load("res://assets/ui/az_%s.png" % ICONE_AZIONI.get(a.id, "altro"))
		ic.custom_minimum_size = Vector2(0, 28)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.modulate = Color(0.75, 1.0, 0.9) if not b.disabled else Color(0.35, 0.45, 0.45)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(ic)
		var l = etichetta(NOMI_AZIONI.get(a.id, a.testo), 13, TESTO if not b.disabled else Color(0.42, 0.5, 0.5), true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(l)
		if a.costo > 0:
			var pip = Control.new()
			pip.custom_minimum_size = Vector2(0, 6)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var n: int = a.costo
			var acceso: bool = not b.disabled
			pip.draw.connect(func():
				var w0: float = pip.size.x * 0.5 - n * 7.0 + 2.0
				for k in n:
					pip.draw_rect(Rect2(w0 + k * 14.0, 0, 10, 5), GIALLO if acceso else Color(0.3, 0.32, 0.3)))
			vb.add_child(pip)
		var id: String = a.id
		b.pressed.connect(func(): _rispondi({"id": id}))
		dock.add_child(b)

var carta_box: PanelContainer

var carta_tr: TextureRect

var carta_lbl: Label

var carta_img := ""

var carta_t := 0.0

func _su_fx(tipo: String, dati: Dictionary) -> void:
	mappa.fx(tipo, dati)
	if vista3d:
		vista3d.fx(tipo, dati)
	suoni.fx(tipo, dati)
	_regia_fx(tipo, dati)

# ---------------------------------------------------------------------
#  Regia: la vista segue l'azione in corso, mostra per qualche secondo dove
#  compaiono gli Intrusi e poi torna sul personaggio che sta agendo.
# ---------------------------------------------------------------------
var regia_pg := -1
var regia_fino := 0.0
var regia_torna := false
var orologio := 0.0
var rumore_box: PanelContainer = null
var rumore_t := 0.0
var t_suono_fuoco := 0.0

func _regia_fx(tipo: String, d: Dictionary) -> void:
	if g == null:
		return
	match tipo:
		"passi":
			regia_pg = d.pg
			_inquadra(d.a)
			if g.stanze.has(d.a) and g.stanze[d.a].fuoco:
				suoni.suona("fiamma", -2.0)
		"sparo", "raffica", "granata":
			regia_pg = d.get("pg", regia_pg)
			_inquadra(d.get("dove", ""))
		"attacco", "ferita":
			_inquadra(d.get("dove", ""))
		"rumore":
			regia_pg = d.pg
			_inquadra(d.dove, 1.3, true)
			if in_3d:
				_mostra_rumore(d.v)
		"segnale":
			_inquadra(d.dove, 1.0, true)
		"comparsa", "regina":
			_inquadra(d.get("dove", ""), 2.4, true)

## inquadra un luogo; con «tenere» lo si guarda per qualche secondo e poi si torna sul personaggio
func _inquadra(luogo: String, tenere := 0.0, forte := false) -> void:
	if luogo == "" or tavolo == null:
		return
	if orologio < regia_fino and not forte:
		return
	# chi ha appena mosso la mappa a mano non viene disturbato per qualche secondo
	if in_3d and vista3d:
		if vista3d.tempo - vista3d.ultimo_tocco < 6.0:
			return
		vista3d.vai_a(luogo, 7.0 if forte else 9.0)
	else:
		if mappa.tempo - mappa.ultimo_tocco < 6.0:
			return
		mappa.vai_a(luogo, 0.75 if forte else 0.55)
	if tenere > 0.0:
		regia_fino = orologio + tenere
		regia_torna = true

func _regia_process(d: float) -> void:
	orologio += d
	if regia_torna and orologio >= regia_fino:
		regia_torna = false
		if regia_pg >= 0 and regia_pg < g.pg.size() and g.pg[regia_pg].stato == "attivo":
			_inquadra(g.pg[regia_pg].pos)
	if rumore_box and rumore_box.visible:
		rumore_t -= d
		rumore_box.modulate.a = clampf(rumore_t / 0.4, 0.0, 1.0)
		if rumore_t <= 0.0:
			rumore_box.visible = false
	# il crepitio del fuoco si sente solo guardando da vicino una stanza in fiamme
	t_suono_fuoco -= d
	if t_suono_fuoco <= 0.0:
		t_suono_fuoco = 0.25
		var qui := ""
		var vicino := false
		if in_3d and vista3d:
			qui = vista3d.luogo_al_centro()
			vicino = vista3d.dist <= 12.0
		else:
			qui = mappa.luogo_al_centro()
			vicino = mappa.zoom >= 0.4
		var f: bool = vicino and qui != "" and g.stanze.has(qui) and g.stanze[qui].fuoco
		if not f and regia_pg >= 0 and regia_pg < g.pg.size():
			var pp: Dictionary = g.pg[regia_pg]
			f = pp.stato == "attivo" and g.stanze.has(pp.pos) and g.stanze[pp.pos].fuoco
		suoni.fuoco_qui = f

## risultato del dado Rumore in grande (vista 3D)
func _mostra_rumore(v) -> void:
	if area_mappa == null:
		return
	if rumore_box == null:
		rumore_box = PanelContainer.new()
		rumore_box.add_theme_stylebox_override("panel", stile("pannello_chiaro", 18, 14))
		rumore_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		area_mappa.add_child(rumore_box)
		var l := etichetta("", 46, GIALLO, true)
		l.name = "testo"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rumore_box.add_child(l)
	var lab: Label = rumore_box.get_node("testo")
	lab.text = "RUMORE: PERICOLO!" if v is String else "RUMORE: %d" % v
	lab.add_theme_color_override("font_color", ROSSO if v is String else GIALLO)
	rumore_box.visible = true
	rumore_box.modulate.a = 1.0
	rumore_box.reset_size()
	rumore_box.position = Vector2((area_mappa.size.x - rumore_box.size.x) * 0.5, area_mappa.size.y * 0.12)
	rumore_t = 2.2

func _su_carta(img: String, titolo: String) -> void:
	if tavolo == null or area_mappa == null:
		return
	if carta_box == null:
		carta_box = PanelContainer.new()
		carta_box.add_theme_stylebox_override("panel", stile("pannello_chiaro", 20, 12))
		area_mappa.add_child(carta_box)
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		carta_box.add_child(v)
		carta_lbl = etichetta("", 15, GIALLO, true)
		carta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(carta_lbl)
		carta_tr = TextureRect.new()
		carta_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		carta_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		carta_tr.mouse_filter = Control.MOUSE_FILTER_STOP
		carta_tr.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed:
				mostra_dettaglio(carta_img, "", ""))
		v.add_child(carta_tr)
	carta_img = img
	carta_lbl.text = titolo.to_upper()
	var tx: Texture2D = carica("res://assets/carte/%s.webp" % img)
	carta_tr.texture = tx
	var orizz: bool = tx != null and tx.get_width() > tx.get_height()
	var h: float = clampf(area_mappa.size.y * 0.42, 180.0, 330.0)
	carta_tr.custom_minimum_size = Vector2(h * 1.46, h * 0.68) if orizz else Vector2(h * 0.734, h)
	carta_box.reset_size()
	carta_box.position = Vector2(area_mappa.size.x - carta_box.get_combined_minimum_size().x - 10, 10)
	carta_box.visible = true
	carta_t = 7.0
