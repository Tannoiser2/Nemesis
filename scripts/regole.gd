class_name Regole
extends RefCounted
## Motore di Nemesis: Retaliation. Contiene lo stato completo della partita e tutte le regole.
## Ogni scelta di un giocatore passa da chiedi(): per i personaggi del computer risponde l'IA,
## per gli umani l'interfaccia (segnale richiesta -> funzione rispondi()).

signal richiesta(pg: int, tipo: String, dati: Dictionary)
signal risposta(valore)
signal cambiato
signal messaggio(testo: String, tipo: String)
signal dado(tipo: String, valore)
signal finita(esito: Dictionary)
signal carta(img: String, titolo: String)
signal fx(tipo: String, dati: Dictionary)      # effetti per grafica e suoni (spari, ferite, versi...)   # una carta pescata da mostrare (Evento, Attacco, Esplorazione...)

const DADO_RUMORE := ["P", 1, 2, 2, 3, 3, 4, 4, 4, "P"]
const DADO_RAFFICA := [1, 2, 3, 1, 1, "4!"]
const DADO_SPARO := ["M", 4, 5, 3, 4, 5, 2, "C"]
const PESCA_OBIETTIVO := [3, 2, 2, 1, 1]
const GRANDEZZA := {"regina": 4, "drone": 3, "adulto": 2, "larva": 1}
const NOME_INTRUSO := {"regina": "Regina", "drone": "Drone", "adulto": "Adulto", "larva": "Larva"}
const ULTIMO_ROUND := 14

var D: Dictionary = {}
var rng = RandomNumberGenerator.new()
var ia = null
var eff = null
var veloce = false
var in_attesa = false

# --- stato della partita (tutto serializzabile) ---
var modo = "semi"
var round = 1
var lander_round = 10
var lander = "volo"
var auto_round = -1
var auto_rimossa = false
var aa: Array = []
var aa_rimossi = false
var aa_visto = false        # qualcuno ha guardato i segnalini Antiaereo (Controllo supporto vitale B)
var supporto = {"A": false, "B": false, "C": false}
var supporto_rimosso = false
var hib_attivo = false
var hib_scoperto = false
var reattore_spento = false
var distrutta = false
var stanze = {}
var corridoi = {}
var intrusi: Array = []
var prossimo_id = 1
var sacca: Array = []
var pile = {"larva": [], "adulto": [], "drone": [], "regina": []}
var limiti = {"larva": 8, "adulto": 8, "drone": 4, "regina": 1}
var mazzi = {}
var scarti = {}
var pile_stanze = {"A": [], "B": [], "C": [], "?": []}
var pila_corridoi: Array = []
var regina_viva = true
var regina_colpi = 0
var uova = 5
var nido_distrutto = false
var robot = {}
var obiettivo_track = 0
var compiti: Array = []
var pg: Array = []
var primo = 0
var corrente = -1
var fase = ""
var diario: Array = []
var uova_fuori = 0
var dati_fuori_lander = 0
var dati_fuori = 0
var robot_in_reattore_mai = false
var finita_partita = false
var esito = {}
var lander_stanza = Mappa.ATTERRAGGIO   # dove atterra il Lander (il Sistema di manovra orbitale del Pilota può cambiarla)
var uav = {}                # UAV dell'Operatrice UAV: {"pos": stanza, "pg": indice}; vuoto se non c'è
var movimento_dest = ""   # stanza di arrivo durante un Movimento (per "Fiuto del sangue")

func _init(dati: Dictionary) -> void:
	D = dati

# =====================================================================
#  Scelte
# =====================================================================

## Chiede una decisione al personaggio p. tipo: "opzione" (dati.opzioni = [{id,testo,...}]),
## "carte" (dati.n, dati.min, dati.filtro) o "si_no". Restituisce la scelta (null = annulla).
func chiedi(p: int, tipo: String, dati: Dictionary):
	if p < 0 or p >= pg.size() or pg[p].ia:
		return ia.decidi(self, p, tipo, dati)
	in_attesa = true
	cambiato.emit()
	richiesta.emit(p, tipo, dati)
	var v = await risposta
	in_attesa = false
	return v

func rispondi(v) -> void:
	risposta.emit(v)

func scegli_opzione(p: int, testo: String, opzioni: Array, annulla := false):
	if opzioni.is_empty():
		return null
	if opzioni.size() == 1 and not annulla:
		return opzioni[0].id
	return await chiedi(p, "opzione", {"testo": testo, "opzioni": opzioni, "annulla": annulla})

func si_no(p: int, testo: String) -> bool:
	var v = await chiedi(p, "si_no", {"testo": testo})
	return v == true

func info(t: String, tipo := "info") -> void:
	diario.append({"r": round, "t": t, "k": tipo})
	if diario.size() > 400:
		diario.pop_front()
	messaggio.emit(t, tipo)

func pausa(s := 0.35) -> void:
	cambiato.emit()
	if veloce or Engine.get_main_loop() == null:
		return
	await Engine.get_main_loop().create_timer(s).timeout

# =====================================================================
#  Preparazione
# =====================================================================

func mescola(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t

func copia(x):
	return x.duplicate(true)

func def_stanza(id: String) -> Dictionary:
	for s in D.stanze:
		if s.id == id:
			return s
	return {}

## scelte: [{id personaggio, ia}] nell'ordine dei posti; opzioni: {modo, seme, compiti_coop}
func prepara(scelte: Array, opzioni: Dictionary) -> void:
	modo = opzioni.get("modo", "semi")
	if scelte.size() == 1:
		modo = "coop"
	if opzioni.has("seme"):
		rng.seed = int(opzioni.seme)
	else:
		rng.randomize()
	var n = scelte.size()
	# Sezioni
	aa = [rng.randf() < 0.5]
	aa.append(not aa[0])
	robot = {"carta": copia(D.robot[rng.randi_range(0, D.robot.size() - 1)]), "pos": Mappa.IBERNATORIO, "guasto": false,
		"rivelato": false, "cintura": [{"t": "M", "v": 2}, {"t": "O"}]}
	# stanze fisse
	stanze[Mappa.ATTERRAGGIO] = nuova_stanza("landing_zone", 0)
	stanze[Mappa.IBERNATORIO] = nuova_stanza("hibernatorium", 0)
	# corridoi stampati dell'Ibernatorio
	var hibc = {"W": 1, "E": 4, "SW": 2, "SE": 3}
	for d in hibc:
		var v = Mappa.vicina(Mappa.IBERNATORIO, d)
		corridoi[Mappa.chiave_corr(Mappa.IBERNATORIO, v)] = {"id": hibc[d] * 10, "img": "", "rumore": hibc[d], "porta_slot": false,
			"porta_lato": "", "porta": "", "rinf": false, "seg": false, "hib": true}
	# pile
	pila_corridoi = copia(D.corridoi)
	mescola(pila_corridoi)
	var num = 1
	for s in D.stanze:
		if s.id in ["landing_zone", "hibernatorium"]:
			continue
		pile_stanze[s.sez].append(s.id)
	for k in pile_stanze:
		mescola(pile_stanze[k])
	# 3 corridoi attorno alla Zona d'atterraggio
	for d in ["NE", "E", "SE"]:
		var v = Mappa.vicina(Mappa.ATTERRAGGIO, d)
		if v != "":
			piazza_corridoio(Mappa.ATTERRAGGIO, v)
	# Intrusi
	var tok_adulti = [3, 2, 3, 3, 2, 4, 2, 4, 4, 2, 4, 3, 2, 3, 2, 3]
	var tok_droni = [2, 2, 2, 3, 2, 1, 1, 3]
	for v in tok_adulti:
		pile.adulto.append({"t": "adulto", "n": v})
	for v in tok_droni:
		pile.drone.append({"t": "drone", "n": v})
	for i in 6:
		pile.larva.append({"t": "larva", "n": 1})
	for i in 9:
		pile.regina.append({"t": "regina", "n": 1})
	for k in pile:
		mescola(pile[k])
	sacca = [{"t": "vuoto", "n": 0}]
	for i in 2:
		aggiungi_in_sacca("larva")
	for i in 3 + n:
		aggiungi_in_sacca("adulto")
	# mazzi
	mazzi.esplorazione = copia(D.esplorazione)
	mazzi.eventi = copia(D.eventi)
	mazzi.attacchi = copia(D.attacchi)
	mazzi.regina = copia(D.regina)
	mazzi.contaminazione = copia(D.contaminazione)
	mazzi.ferite = copia(D.ferite)
	mazzi.supporto = copia(D.supporto)
	for m in ["G", "R", "V"]:
		mazzi["ogg_" + m] = []
	for o in D.oggetti:
		mazzi["ogg_" + o.mazzo].append(copia(o))
	for k in mazzi:
		mescola(mazzi[k])
		scarti[k] = []
	# Personaggi
	var numeri = range(1, n + 1)
	mescola(numeri)
	for i in n:
		var def: Dictionary = {}
		for d in D.personaggi:
			if d.id == scelte[i].id:
				def = d
		var p = {"i": i, "id": def.id, "nome": def.nome, "rango": def.rango, "colore": def.colore, "numero": numeri[i],
			"ia": scelte[i].get("ia", true), "pos": Mappa.ATTERRAGGIO, "salute": 0, "ferite": [], "oss": 7, "soffoca": false,
			"mani": [null, null], "sotto": [], "zaino": [], "armatura": null, "cintura": [null, null, null, null],
			"mazzo": [], "mano": [], "scarti": [], "larva": false, "stato": "attivo", "passato": false, "obiettivi": [],
			"scelto": -1, "uova": 0, "dati": false, "azioni": 0, "adrenalina": false, "fuga": "", "contam_fuori": 0,
			"nome_giocatore": scelte[i].get("nome", def.nome)}
		# origine dell'Appaltatore (espansione): carte, arma e oggetto propri
		var orig: Dictionary = {}
		if def.id == "contractor":
			for o in D.get("origini_appaltatore", []):
				if o.id == scelte[i].get("origine", "consultant") and o.id != "consultant":
					orig = o
		var carte: Array = D.azioni[def.id]
		if not orig.is_empty():
			carte = carte.filter(func(c): return c.img.contains("_s")) + orig.carte
			p.origine = orig.id
			p.nome = def.nome + " " + orig.nome
			p.volto = "contr_" + orig.id
		for c in carte:
			var cc: Dictionary = copia(c)
			cc.k = "azione"
			cc.pers = def.id
			p.mazzo.append(cc)
		mescola(p.mazzo)
		if orig.is_empty():
			p.mani[0] = nuovo_oggetto(def.arma)
			if def.has("arma2"):
				p.armatura = nuovo_oggetto(def.arma2)
		else:
			var arma: Dictionary = nuovo_oggetto(orig.arma)
			arma.proiettili = int(orig.arma.get("proiettili", 0))
			p.mani[0] = arma
			var it: Dictionary = nuovo_oggetto(orig.ogg)
			match it.tipo:
				"armatura":
					p.armatura = it
				"pesante":
					p.mani[1] = it
				_:
					p.zaino.append(it)
		p.tessuti = 0
		p.connessione = false
		if def.id == "uav_operator":
			uav = {"pos": Mappa.ATTERRAGGIO, "pg": i}
		pg.append(p)
	# obiettivi / compiti
	if modo == "coop":
		var lst: Array = copia(D.coop)
		mescola(lst)
		var nc: int = opzioni.get("compiti_coop", n)
		for i in mini(nc, lst.size()):
			compiti.append(lst[i])
	else:
		var mis: Array = D.obiettivi_missione.filter(func(o): return o.min <= n)
		var pri: Array = D.obiettivi_privati.filter(func(o): return o.min <= n)
		var comp: Array = D.compiti.filter(func(o): return o.min <= n)
		mescola(mis)
		mescola(pri)
		mescola(comp)
		compiti = [comp[0]]
		for i in n:
			pg[i].obiettivi = [copia(pri[i]), copia(mis[i])]
	primo = 0
	for p in pg:
		pesca(p.i, 5)
	info("La squadra atterra nella Struttura. Round 1.")

func nuova_stanza(id: String, num: int) -> Dictionary:
	return {"def": id, "fuoco": false, "guasto": false, "sic": 0, "num": num}

func nuovo_oggetto(o: Dictionary) -> Dictionary:
	var x: Dictionary = copia(o)
	x.guasto = false
	x.segnalini = 0
	x.gettoni = []
	for s in x.get("slot", []):
		match s:
			"M":
				x.gettoni.append({"t": "M", "v": 2})
			"G":
				x.gettoni.append({"t": "G"})
			"O":
				x.gettoni.append({"t": "O"})
			"K":
				x.gettoni.append({"t": "K"})
			_:
				x.gettoni.append(null)
	return x

func aggiungi_in_sacca(t: String) -> void:
	if pile[t].is_empty():
		return
	sacca.append(pile[t].pop_front())

func pesca_da(mazzo: String):
	if mazzi[mazzo].is_empty():
		if scarti[mazzo].is_empty():
			return null
		mazzi[mazzo] = scarti[mazzo]
		scarti[mazzo] = []
		mescola(mazzi[mazzo])
	return mazzi[mazzo].pop_front()

# =====================================================================
#  Geometria della partita
# =====================================================================

## (espansione Sangrevores: ridefinite in sangrevori.gd)
func sang() -> bool:
	return false

func schiusa_finale_sang(_p: Dictionary) -> bool:
	return true

## segnalini Rumore (espansione Sangrevores: diventano Ombre, ridefinite in sangrevori.gd)
func metti_rumore(k: String) -> void:
	corridoi[k].seg = true

func togli_rumore(k: String) -> void:
	corridoi[k].seg = false

func segna_esplorazione(k: String, _carta: Dictionary, _d: String) -> void:
	corridoi[k].seg = true

func piazza_corridoio(da: String, verso: String) -> String:
	var k = Mappa.chiave_corr(da, verso)
	if corridoi.has(k) or pila_corridoi.is_empty():
		return ""
	var c: Dictionary = pila_corridoi.pop_front()
	corridoi[k] = {"id": c.id, "img": c.img, "rumore": c.rumore, "porta_slot": c.porta, "porta_lato": da if c.porta else "",
		"porta": "", "rinf": false, "seg": false, "hib": false}
	return k

func corridoi_di(s: String) -> Array:
	var l = []
	for d in Mappa.DIREZIONI:
		var v = Mappa.vicina(s, d)
		if v == "":
			continue
		var k = Mappa.chiave_corr(s, v)
		if corridoi.has(k):
			l.append(k)
	return l

func altro_capo(k: String, s: String) -> String:
	var e = Mappa.estremi(k)
	return e[1] if e[0] == s else e[0]

func inesplorato(k: String) -> bool:
	var e = Mappa.estremi(k)
	return not (stanze.has(e[0]) and stanze.has(e[1]))

func porta_chiusa(k: String) -> bool:
	return corridoi[k].porta == "chiusa"

func stanze_vicine(s: String) -> Array:
	var l = []
	for k in corridoi_di(s):
		var o = altro_capo(k, s)
		if stanze.has(o):
			l.append(o)
	return l

func sezioni_corr(k: String) -> Array:
	var e = Mappa.estremi(k)
	var a = Mappa.sezione(e[0])
	var b = Mappa.sezione(e[1])
	return [a] if a == b else [a, b]

func ordina_corridoi(lst: Array) -> Array:
	var l = lst.duplicate()
	l.sort_custom(func(a, b): return Mappa.ordine_lettura(Mappa.centro_corr(a)) < Mappa.ordine_lettura(Mappa.centro_corr(b)))
	return l

func ordina_stanze(lst: Array) -> Array:
	var l = lst.duplicate()
	l.sort_custom(func(a, b): return Mappa.ordine_lettura(Mappa.centro(a)) < Mappa.ordine_lettura(Mappa.centro(b)))
	return l

func nome_stanza(s: String) -> String:
	if not stanze.has(s):
		return "stanza inesplorata"
	return def_stanza(stanze[s].def).nome

func stanza_scoperta(s: String) -> bool:
	return stanze.has(s) and (s != Mappa.IBERNATORIO or hib_scoperto)

func supporto_attivo(sez: String) -> bool:
	return not supporto_rimosso and supporto[sez]

func sicura(s: String) -> bool:
	if not stanze.has(s):
		return false
	return def_stanza(stanze[s].def).get("sempre_sicura", false) or stanze[s].sic > 0

func ha_computer(s: String) -> bool:
	if corrente >= 0 and corrente < pg.size() and pg[corrente].pos == s and pg[corrente].stato == "attivo":
		var ar = pg[corrente].armatura
		if ar != null and ar.id == "wheelchair" and not ar.guasto:
			return true
	return stanze.has(s) and def_stanza(stanze[s].def).get("pc", false)

func icone_oggetto(s: String) -> String:
	return def_stanza(stanze[s].def).get("ogg", "") if stanze.has(s) else ""

# =====================================================================
#  Personaggi: ordine di turno, salute, ossigeno, carte
# =====================================================================

func ordine_turno(tutti := false) -> Array:
	var l = []
	for k in pg.size():
		var i = (primo + k) % pg.size()
		if tutti or pg[i].stato == "attivo":
			l.append(i)
	return l

func nel_complesso(i: int) -> bool:
	return pg[i].stato == "attivo"

func pg_in(s: String) -> Array:
	return ordine_turno().filter(func(i): return pg[i].pos == s)

func intrusi_in(s: String) -> Array:
	return intrusi.filter(func(x): return x.st == s)

func intrusi_corr(k: String) -> Array:
	return intrusi.filter(func(x): return x.co == k)

func in_combattimento(i: int) -> bool:
	return not intrusi_in(pg[i].pos).is_empty()

func coperta(p: Dictionary, slot: int) -> bool:
	return slot < 9 and int(slot / 3) < p.ferite.size()

func stato_salute(p: Dictionary) -> String:
	if p.salute >= 6:
		return "pesante"
	if p.salute >= 3:
		return "ferito"
	return "sano"

func perdi_salute(i: int, n: int, da_attacco := false) -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo" or n <= 0:
		return
	if da_attacco and p.armatura != null and p.armatura.id == "tactical_armor":
		n -= 1
		if n <= 0:
			info("%s: l'armatura tattica assorbe il colpo." % p.nome)
			return
	fx.emit("ferita", {"pg": i, "n": n, "dove": p.pos})
	for k in n:
		var nx: int = p.salute + 1
		while nx <= 9 and coperta(p, nx):
			nx += 1
		if nx > 9:
			muori(i, "per le ferite")
			return
		if nx >= 6 and p.salute < 6 and p.armatura != null:
			info("%s: l'armatura si rompe (%s)." % [p.nome, p.armatura.nome])
			p.armatura = null
		p.salute = nx
	info("%s perde %d Salute." % [p.nome, n], "pericolo")

func recupera_salute(i: int, n: int) -> void:
	var p: Dictionary = pg[i]
	for k in n:
		var nx: int = p.salute - 1
		while nx >= 0 and coperta(p, nx):
			nx -= 1
		if nx < 0:
			break
		p.salute = nx
	info("%s recupera Salute." % p.nome)

func aggiungi_ferita(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	if p.armatura != null:
		if p.armatura.id == "bulletproof_vest":
			info("%s: il giubbotto antiproiettile evita la Ferita grave e si rompe." % p.nome)
			p.armatura = null
			return
		if p.armatura.id == "heavy_armor":
			if await si_no(i, "Armatura pesante: perdere 2 Salute invece di prendere la Ferita grave?"):
				perdi_salute(i, 2)
				return
		if p.armatura.id == "makeshift_armor" and not p.armatura.guasto:
			if await si_no(i, "Armatura improvvisata: metti un Malfunzionamento e perdi 1 Salute invece di prendere la Ferita grave?"):
				p.armatura.guasto = true
				perdi_salute(i, 1)
				return
	if p.ferite.size() >= 3:
		muori(i, "per le troppe Ferite gravi")
		return
	var f = pesca_da("ferite")
	if f == null:
		return
	p.ferite.append(f)
	info("%s subisce una Ferita grave: %s." % [p.nome, f.nome], "pericolo")
	carta.emit(f.img, "Ferita grave di " + p.nome)
	if coperta(p, p.salute):
		var nx: int = p.salute
		while nx <= 9 and coperta(p, nx):
			nx += 1
		if nx > 9:
			muori(i, "per le ferite")
			return
		if nx >= 6 and p.salute < 6 and p.armatura != null:
			p.armatura = null
		p.salute = nx
	if f.id == "arm" and p.mani[0] != null and p.mani[1] != null:
		var k = await scegli_opzione(i, "Ferita al braccio: quale Oggetto scarti?", [
			{"id": 0, "testo": p.mani[0].nome}, {"id": 1, "testo": p.mani[1].nome}])
		scarta_oggetto(i, p.mani[int(k)])

func ha_ferita(p: Dictionary, id: String) -> bool:
	for f in p.ferite:
		if f.id == id:
			return true
	return false

func scarta_ferita(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.ferite.is_empty():
		return
	var k = 0
	if p.ferite.size() > 1:
		var op = []
		for j in p.ferite.size():
			op.append({"id": j, "testo": p.ferite[j].nome})
		k = int(await scegli_opzione(i, "Quale Ferita grave scarti?", op))
	var f = p.ferite[k]
	p.ferite.remove_at(k)
	scarti.ferite.append(f)
	info("%s scarta la Ferita grave %s." % [p.nome, f.nome])

func aggiungi_contaminazione(i: int, n := 1) -> void:
	var p: Dictionary = pg[i]
	for k in n:
		if p.armatura != null and p.armatura.id == "biohazard_armor":
			perdi_salute(i, 1)
			continue
		var c = pesca_da("contaminazione")
		if c == null:
			continue
		c.k = "contam"
		p.scarti.append(c)
	info("%s prende %d Contaminazione." % [p.nome, n], "pericolo")

func perdi_ossigeno(i: int, n := 1) -> void:
	if OS.has_environment("DIAG_NOOX"):
		return
	var p: Dictionary = pg[i]
	for k in n:
		if p.oss > 0:
			p.oss -= 1
		elif p.soffoca:
			if OS.has_environment("DIAG_OSS"):
				print("DIAG soffoca R%d pos=%s sez=%s lsA=%s O_cint=%d lander=%s lsca=%s rim=%s" % [round, str(stanze[p.pos].def) if stanze.has(p.pos) else "?", Mappa.sezione(p.pos), str(supporto.A), conta_gettoni(p, "O"), lander, ("guasto" if stanze[stanze.keys().filter(func(k): return stanze[k].def == "lsc_a")[0]].guasto else "ok") if stanze.keys().any(func(k): return stanze[k].def == "lsc_a") else "no", str(supporto_rimosso)])
			muori(i, "per soffocamento")
			return
		else:
			p.soffoca = true
			info("%s sta soffocando! Deve trovare Ossigeno entro il prossimo turno." % p.nome, "pericolo")

func guadagna_ossigeno(i: int, n: int) -> void:
	var p: Dictionary = pg[i]
	p.oss = mini(7, p.oss + n)
	p.soffoca = false

func muori(i: int, perche := "") -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo" and p.stato != "lander":
		return
	p.stato = "morto"
	if OS.has_environment("DIAG_MORTE"):
		print("DIAGM R%d p%d %s sez=%s def=%s intr=%d sic=%d comp=%d fase=%s" % [round, i, perche.substr(0, 12), Mappa.sezione(p.pos), str(stanze[p.pos].def) if stanze.has(p.pos) else "?", intrusi_in(p.pos).size(), stanze[p.pos].sic if stanze.has(p.pos) else 0, pg_in(p.pos).size(), str(fase)])
	fx.emit("morte_pg", {"pg": i, "dove": p.pos})
	info("%s è morto %s." % [p.nome, perche], "morte")
	# gli oggetti vanno persi
	for h in 2:
		p.mani[h] = null
	p.zaino = []
	p.sotto = []
	if p.uova > 0:
		p.uova = 0

func dimensione_mano(p: Dictionary) -> int:
	return 4 if ha_ferita(p, "body") else 5

func pesca(i: int, n: int) -> void:
	var p: Dictionary = pg[i]
	for k in n:
		if p.mazzo.is_empty():
			if p.scarti.is_empty():
				return
			p.mazzo = p.scarti
			p.scarti = []
			mescola(p.mazzo)
		p.mano.append(p.mazzo.pop_front())

func carte_pagabili(p: Dictionary) -> Array:
	var l = []
	for j in p.mano.size():
		if p.mano[j].k == "azione":
			l.append(j)
	return l

## fa scartare n carte Azione (non Contaminazione) dalla mano; false se non può
func paga(i: int, n: int, escludi := -1) -> bool:
	if n <= 0:
		return true
	var p: Dictionary = pg[i]
	var ok = carte_pagabili(p).filter(func(j): return j != escludi)
	if ok.size() < n:
		return false
	var scelte = await chiedi(i, "carte", {"testo": "Scegli %d carta/e da scartare per pagare." % n, "n": n, "min": n, "filtro": ok})
	if scelte == null or scelte.size() < n:
		return false
	var lst: Array = scelte.duplicate()
	lst.sort()
	lst.reverse()
	for j in lst:
		p.scarti.append(p.mano[j])
		p.mano.remove_at(j)
	return true

# =====================================================================
#  Oggetti ed Equipaggiamento tattico
# =====================================================================

func armi(p: Dictionary) -> Array:
	var l = []
	for h in 2:
		if p.mani[h] != null and ("distanza" in p.mani[h].tratti or "mischia" in p.mani[h].tratti):
			l.append(p.mani[h])
	for o in p.sotto:
		if o.id == "bayonet":
			l.append(o)
	if p.armatura != null and "mischia" in p.armatura.tratti:
		l.append(p.armatura)
	return l

func munizioni_arma(p: Dictionary, a: Dictionary) -> int:
	if "senza_munizioni" in a.tratti:
		return 99
	if "proiettili" in a.tratti:
		return int(a.get("proiettili", 0))
	var n = 0
	for g in a.gettoni:
		if g != null and g.t == "M":
			n += g.v
	if p.armatura != null and p.armatura.id == "autoloader_belt":
		for g in p.armatura.gettoni:
			if g != null and g.t == "M":
				n += g.v
	return n

func arma_a_distanza_pronta(p: Dictionary, a: Dictionary) -> bool:
	return "distanza" in a.tratti and not a.guasto and munizioni_arma(p, a) > 0

## arma con cui si può fare una Raffica (il fucile di precisione la fa anche senza Munizioni)
func pronta_raffica(p: Dictionary, a: Dictionary) -> bool:
	return arma_a_distanza_pronta(p, a) or (a.id == "sniper_rifle" and not a.guasto)

## spende 1 unità di munizioni (mezzo segnalino)
func spendi_munizioni(p: Dictionary, a: Dictionary, n := 1) -> void:
	if "proiettili" in a.tratti:
		a.proiettili = maxi(0, int(a.get("proiettili", 0)) - n)
		return
	if "senza_munizioni" in a.tratti:
		# Sparachiodi: invece di spendere Munizioni si mette un Malfunzionamento
		if a.id == "nail_gun":
			a.guasto = true
			info("Lo sparachiodi si inceppa.")
		return
	for k in n:
		var fatto = false
		var fonti: Array = [a]
		if p.armatura != null and p.armatura.id == "autoloader_belt":
			fonti.append(p.armatura)
		for f in fonti:
			if fatto:
				break
			# prima i mezzi segnalini
			for v in [1, 2]:
				if fatto:
					break
				for j in f.gettoni.size():
					var g = f.gettoni[j]
					if g != null and g.t == "M" and g.v == v:
						g.v -= 1
						if g.v <= 0:
							f.gettoni[j] = null
						fatto = true
						break

func tutti_oggetti(p: Dictionary) -> Array:
	var l = []
	for h in 2:
		if p.mani[h] != null:
			l.append(p.mani[h])
	l.append_array(p.sotto)
	l.append_array(p.zaino)
	if p.armatura != null:
		l.append(p.armatura)
	return l

func scarta_oggetto(i: int, o: Dictionary) -> void:
	var p: Dictionary = pg[i]
	for h in 2:
		if p.mani[h] == o:
			p.mani[h] = null
	p.sotto.erase(o)
	p.zaino.erase(o)
	if p.armatura == o:
		p.armatura = null
	if o.has("mazzo"):
		scarti["ogg_" + o.mazzo].append(o)
	elif D.supporto.any(func(s): return s.id == o.id):
		scarti.supporto.append(o)

func spazio_mani(p: Dictionary) -> int:
	var n = 0
	var max_mani = 1 if ha_ferita(p, "arm") else 2
	for h in max_mani:
		if p.mani[h] == null:
			n += 1
	return n

## dà un oggetto al personaggio, chiedendo cosa scartare se le mani sono piene
func ottieni_oggetto(i: int, o: Dictionary) -> void:
	var p: Dictionary = pg[i]
	var x = nuovo_oggetto(o) if not o.has("gettoni") else o
	if x.tipo == "pesante":
		var max_mani = 1 if ha_ferita(p, "arm") else 2
		var libera = -1
		for h in max_mani:
			if p.mani[h] == null:
				libera = h
				break
		if libera < 0:
			var op = [{"id": -1, "testo": "Rinuncia a " + x.nome}]
			for h in max_mani:
				op.append({"id": h, "testo": "Scarta " + p.mani[h].nome})
			var k = await scegli_opzione(i, "Mani piene: cosa fai?", op)
			if k == null or int(k) < 0:
				scarta_oggetto(i, x)
				return
			scarta_oggetto(i, p.mani[int(k)])
			libera = int(k)
		p.mani[libera] = x
	elif x.tipo == "armatura":
		if stato_salute(p) == "pesante":
			info("%s è gravemente ferito: non può indossare %s." % [p.nome, x.nome])
			scarta_oggetto(i, x)
			return
		if p.armatura != null:
			if not await si_no(i, "Sostituire %s con %s?" % [p.armatura.nome, x.nome]):
				scarta_oggetto(i, x)
				return
			scarta_oggetto(i, p.armatura)
		p.armatura = x
	else:
		p.zaino.append(x)
	info("%s ottiene %s." % [p.nome, x.nome])
	if "gratis" in x.tratti and eff != null:
		if await si_no(i, "Usare subito %s gratis?" % x.nome):
			await eff.usa_oggetto(i, x)

## mette un segnalino tattico in uno spazio libero adatto; false se non c'è posto
func metti_gettone(i: int, t: String) -> bool:
	var p: Dictionary = pg[i]
	var g = {"t": t}
	if t == "M":
		g.v = 2
		# prima nelle armi con spazio munizioni libero
		for o in tutti_oggetti(p):
			for j in o.gettoni.size():
				if o.gettoni[j] == null and o.slot[j] == "M":
					o.gettoni[j] = g
					return true
	for o in tutti_oggetti(p):
		for j in o.gettoni.size():
			if o.gettoni[j] == null and (o.slot[j] == t or o.slot[j] == "Q"):
				o.gettoni[j] = g
				return true
	for j in 4:
		if p.cintura[j] == null:
			p.cintura[j] = g
			return true
	return false

func conta_gettoni(p: Dictionary, t: String) -> int:
	var n = 0
	for g in p.cintura:
		if g != null and g.t == t:
			n += 1
	for o in tutti_oggetti(p):
		if "distanza" in o.tratti and t == "M":
			continue
		for g in o.gettoni:
			if g != null and g.t == t:
				n += 1
	return n

## toglie un segnalino tattico (dalla cintura o da oggetti non arma)
func togli_gettone(p: Dictionary, t: String) -> bool:
	for j in 4:
		if p.cintura[j] != null and p.cintura[j].t == t:
			p.cintura[j] = null
			return true
	for o in tutti_oggetti(p):
		if "distanza" in o.tratti and t == "M":
			continue
		for j in o.gettoni.size():
			if o.gettoni[j] != null and o.gettoni[j].t == t:
				o.gettoni[j] = null
				return true
	return false

# =====================================================================
#  Intrusi: posizionamento, movimento, attacchi
# =====================================================================

func conta_modelli(t: String) -> int:
	return intrusi.filter(func(x): return x.t == t).size()

func occupazione(k: String) -> int:
	var n = 0
	for x in intrusi_corr(k):
		n += 4 if x.t == "regina" else 1
	return n

## (espansione Neoflesh: ridefinita in neoflesh.gd)
func piazza_neo(tipo: String, dove: String, in_corr: bool, attacca := true, bersaglio := -1) -> Dictionary:
	return {}

func nome_x(x: Dictionary) -> String:
	return NOME_INTRUSO.get(x.t, "Intruso")

func regina_in_gioco() -> Dictionary:
	for x in intrusi:
		if x.t == "regina":
			return x
	return {}

## mette un intruso in una stanza o in un corridoio. Restituisce l'intruso o {}.
func piazza_intruso(t: String, dove: String, in_corr: bool, attacca := true, bersaglio := -1) -> Dictionary:
	if t == "regina" and (not regina_viva or OS.has_environment("DIAG_NOQ")):
		return {}
	if conta_modelli(t) >= limiti[t]:
		return {}
	if in_corr:
		var peso = 4 if t == "regina" else 1
		if occupazione(dove) + peso > 6:
			# i più grandi prendono il posto dei più piccoli
			var piccoli = intrusi_corr(dove).filter(func(x): return GRANDEZZA[x.t] < GRANDEZZA[t])
			piccoli.sort_custom(func(a, b): return GRANDEZZA[a.t] < GRANDEZZA[b.t])
			while occupazione(dove) + peso > 6 and not piccoli.is_empty():
				intrusi.erase(piccoli.pop_front())
			if occupazione(dove) + peso > 6:
				return {}
		corridoi[dove].seg = false
	var x = {"id": prossimo_id, "t": t, "st": "" if in_corr else dove, "co": dove if in_corr else "", "colpi": 0}
	prossimo_id += 1
	intrusi.append(x)
	fx.emit("comparsa", {"id": x.id, "t": t, "dove": dove})
	await pausa(0.8)   # il tempo di vedere dove compare
	info("Compare %s %s." % [{"regina": "la ", "larva": "una ", "drone": "un ", "adulto": "un "}[t] + NOME_INTRUSO[t], ("in un Corridoio" if in_corr else "in " + nome_stanza(dove))], "intruso")
	if not in_corr:
		controlla_lander_stanza(dove)
		if attacca and not pg_in(dove).is_empty():
			await entra_in_stanza(x, dove, bersaglio)
	return x

func controlla_lander_stanza(s: String) -> void:
	if s != lander_stanza:
		return
	for p in pg:
		if p.stato == "lander":
			p.stato = "attivo"
			p.pos = lander_stanza
			info("%s deve scendere dal Lander: un Intruso è nella Zona d'atterraggio!" % p.nome, "pericolo")

## un intruso appena entrato (o piazzato) in una stanza con personaggi: segnalino Sicurezza o attacco
func entra_in_stanza(x: Dictionary, s: String, bersaglio := -1) -> void:
	var presenti = pg_in(s)
	if presenti.is_empty():
		return
	if sicura(s):
		if not def_stanza(stanze[s].def).get("sempre_sicura", false):
			stanze[s].sic -= 1
		info("Il segnalino Sicurezza in %s ferma l'attacco." % nome_stanza(s))
		return
	var t = bersaglio if bersaglio in presenti else presenti[0]
	var ar = pg[t].armatura
	if ar != null and ar.id == "bloody_camouflage" and not ar.guasto and presenti.size() > 1:
		var op = []
		for j in presenti:
			if j != t:
				op.append({"id": j, "testo": pg[j].nome})
		var j = await scegli_opzione(t, "Mimetica insanguinata: chi attacca l'Intruso al tuo posto?", op)
		info("La mimetica insanguinata di %s inganna l'Intruso." % pg[t].nome)
		t = int(j)
	await attacco(x, t)

func rimuovi_intruso(x: Dictionary, perche := "muore") -> void:
	fx.emit("morte", {"id": x.id, "t": x.t, "dove": x.st if x.st != "" else x.co})
	intrusi.erase(x)
	info("%s %s." % [nome_x(x), perche], "uccisione")

## Attacco di un intruso a un personaggio (con le possibilità di prevenirlo)
func attacco(x: Dictionary, i: int) -> void:
	if not intrusi.has(x) or pg[i].stato != "attivo":
		return
	if eff != null and await eff.prevenire_attacco(x, i):
		return
	if x.t == "larva":
		info("Una Larva attacca %s!" % pg[i].nome, "pericolo")
		fx.emit("attacco", {"id": x.id, "t": x.t, "pg": i, "dove": pg[i].pos})
		aggiungi_contaminazione(i, 1)
		if not pg[i].larva:
			pg[i].larva = true
			intrusi.erase(x)
			info("%s è infettato da una Larva!" % pg[i].nome, "morte")
		else:
			intrusi.erase(x)
		return
	var c = pesca_da("attacchi")
	if c == null:
		return
	info("%s attacca %s: %s." % [nome_x(x), pg[i].nome, c.nome], "pericolo")
	fx.emit("attacco", {"id": x.id, "t": x.t, "pg": i, "dove": pg[i].pos})
	await pausa(0.25)
	var ar = pg[i].armatura
	if ar != null and ar.id == "soldier_armor" and not ar.guasto and c.get(x.t, c.adulto) != "mancato":
		if await si_no(i, "Armatura: l'attacco è «%s». Peschi un'altra carta Attacco (devi accettarla)?" % c.nome):
			scarti.attacchi.append(c)
			var c2 = pesca_da("attacchi")
			if c2 != null:
				c = c2
				info("Nuovo attacco: %s." % c.nome, "pericolo")
	var e: String = c.get(x.t, c.adulto)
	carta.emit(c.img, "Attacco a " + pg[i].nome)
	scarti.attacchi.append(c)
	await risolvi_attacco(e, x, i)

func risolvi_attacco(e: String, x: Dictionary, i: int) -> void:
	var p: Dictionary = pg[i]
	match e:
		"morso":
			if stato_salute(p) == "pesante":
				muori(i, "dilaniato da un Intruso")
			else:
				await aggiungi_ferita(i)
				aggiungi_contaminazione(i, 1)
		"perdi1":
			perdi_salute(i, 1, true)
		"perdi2":
			perdi_salute(i, 2, true)
		"perdi3":
			perdi_salute(i, 3, true)
		"perdi1_contam":
			perdi_salute(i, 1, true)
			aggiungi_contaminazione(i, 1)
		"perdi2_contam":
			perdi_salute(i, 2, true)
			aggiungi_contaminazione(i, 1)
		"contam":
			aggiungi_contaminazione(i, 1)
		"fiuto":
			perdi_salute(i, 2, true)
			if movimento_dest != "" and intrusi.has(x):
				x.st = movimento_dest
				x.co = ""
				x.colpi = 0
				info("L'Intruso insegue %s." % p.nome)
		"artigli":
			if stato_salute(p) == "pesante":
				muori(i, "dagli artigli della Regina")
			else:
				var sez = int(p.salute / 3)
				var n = 0
				for s in range(sez + 1, 3):
					if s >= p.ferite.size():
						n += 1
				for k in n + 1:
					await aggiungi_ferita(i)
		"furia":
			for j in pg_in(p.pos):
				if stato_salute(pg[j]) == "pesante":
					muori(j, "nella furia dell'Intruso")
			for j in pg_in(p.pos):
				await aggiungi_ferita(j)
				aggiungi_contaminazione(j, 1)
		"contagio":
			aggiungi_contaminazione(i, 1)
			if not p.larva:
				p.larva = true
				info("%s è infettato da una Larva!" % p.nome, "morte")
		"mancato":
			info("L'attacco va a vuoto.")
			mazzi.attacchi.append_array(scarti.attacchi)
			scarti.attacchi = []
			mescola(mazzi.attacchi)
		"coda":
			if stato_salute(p) != "sano":
				muori(i, "trafitto dalla coda")
			else:
				await aggiungi_ferita(i)
				aggiungi_contaminazione(i, 1)
	cambiato.emit()

# ---------- sacca degli Intrusi ----------

func pesca_sacca() -> Dictionary:
	if sacca.is_empty():
		return {}
	var j = rng.randi_range(0, sacca.size() - 1)
	var t: Dictionary = sacca[j]
	sacca.remove_at(j)
	return t

func restituisci(t: Dictionary) -> void:
	if t.t == "vuoto":
		sacca.append(t)
	elif t.t == "regina" and not regina_viva:
		pass
	else:
		pile[t.t].append(t)

## risolve un segnalino Rumore in un corridoio
func risolvi_rumore(k: String) -> void:
	corridoi[k].seg = false
	var t = await pesca_sacca_reazione()
	if t.is_empty():
		return
	await pausa(0.2)
	match t.t:
		"vuoto":
			info("Silenzio... (segnalino vuoto): 2 Adulti entrano nella sacca.")
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
		"larva":
			await piazza_intruso("larva", k, true)
		"adulto":
			for n in t.n:
				await piazza_intruso("adulto", k, true)
		"drone":
			await piazza_intruso("drone", k, true)
			for n in t.n:
				await piazza_intruso("adulto", k, true)
		"regina":
			if regina_viva:
				var q = regina_in_gioco()
				if q.is_empty():
					await piazza_intruso("regina", k, true)
				else:
					await attiva_regina()
	restituisci(t)

## pesca dalla sacca, con la reazione «Esperienza sul campo» della Xenobiologa (scarta 1 Tessuto, rimetti e ripesca)
## (espansione Xyrians: ridefinite in xyriani.gd)
func esplorazione_xyr(c: Dictionary, da: String) -> String:
	return ""

func dopo_esplorazione_xyr(s: String) -> void:
	pass

func pesca_sacca_xyr() -> Dictionary:
	return pesca_sacca()

func pesca_sacca_reazione() -> Dictionary:
	var t = await pesca_sacca_xyr()
	if t.is_empty():
		return t
	for q in pg:
		if q.stato != "attivo" or q.get("tessuti", 0) <= 0:
			continue
		for c in q.mano:
			if c.k == "azione" and c.get("reazione", "") == "rimetti_sacca":
				var nome = {"vuoto": "il segnalino vuoto", "larva": "una Larva", "adulto": "un Adulto", "drone": "un Drone", "regina": "la Regina"}.get(t.t, t.t)
				if await si_no(q.i, "Esperienza sul campo (reazione): dalla sacca esce %s. Scarti 1 Tessuto per rimetterlo e pescarne un altro?" % nome):
					q.mano.erase(c)
					q.scarti.append(c)
					q.tessuti -= 1
					sacca.append(t)
					t = await pesca_sacca_xyr()
					info("%s rimette il segnalino nella sacca e ne pesca un altro." % q.nome)
					return t
				break
	return t

## risultato Pericolo del dado Rumore: un intruso piomba nella stanza
func pericolo(i: int) -> void:
	var p: Dictionary = pg[i]
	for c in p.mano:
		if c.k == "azione" and c.get("reazione", "") == "ignora_pericolo":
			if await si_no(i, "Inosservata (reazione): ignori il Pericolo?"):
				p.mano.erase(c)
				p.scarti.append(c)
				info("%s passa inosservata." % p.nome)
				return
			break
	var t = await pesca_sacca_reazione()
	if t.is_empty():
		return
	info("Pericolo! Qualcosa piomba dal soffitto su %s..." % p.nome, "pericolo")
	await pausa(0.2)
	match t.t:
		"vuoto":
			info("...ma era solo un rumore. 2 Adulti entrano nella sacca.")
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
		"regina":
			if regina_viva:
				if regina_in_gioco().is_empty():
					await piazza_intruso("regina", p.pos, false, true, i)
				else:
					await attiva_regina(i)
		_:
			await piazza_intruso(t.t, p.pos, false, true, i)
	restituisci(t)

## tiro del dado Rumore per un personaggio
func tiro_rumore(i: int, scappa := false) -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	var v = DADO_RUMORE[rng.randi_range(0, 9)]
	if tutti_oggetti(p).any(func(o): return o.id == "motion_scanner" and not o.guasto) and not carte_pagabili(p).is_empty():
		if await si_no(i, "Rilevatore di movimento: il Rumore dà %s. Scarti 1 carta per ritirare?" % ("PERICOLO" if v is String else str(v))):
			await paga(i, 1)
			v = DADO_RUMORE[rng.randi_range(0, 9)]
			info("%s ritira il dado Rumore." % p.nome)
	dado.emit("rumore", v)
	var colpiti := []
	if not v is String:
		for k0 in corridoi_di(p.pos):
			if (0 if corridoi[k0].rinf else corridoi[k0].rumore) == v:
				colpiti.append(k0)
	fx.emit("rumore", {"pg": i, "v": v, "dove": p.pos, "corridoi": colpiti})
	await pausa(0.9)
	if v is String:
		info("%s tira per il Rumore: PERICOLO." % p.nome, "dado")
		await pericolo(i)
		return
	info("%s tira per il Rumore: %d." % [p.nome, v], "dado")
	for k in ordina_corridoi(corridoi_di(p.pos)):
		var c: Dictionary = corridoi[k]
		var valore: int = 0 if c.rinf else c.rumore
		if valore != v:
			continue
		var dentro = intrusi_corr(k)
		if not dentro.is_empty():
			dentro.sort_custom(func(a, b): return GRANDEZZA[a.t] > GRANDEZZA[b.t])
			var x: Dictionary = dentro[0]
			if porta_chiusa(k) and c.porta_lato == p.pos:
				c.porta = "distrutta"
				info("Un Intruso sfonda la Porta!", "pericolo")
				continue
			x.co = ""
			x.st = p.pos
			x.colpi = 0
			info("Un %s irrompe nella stanza!" % nome_x(x), "pericolo")
			controlla_lander_stanza(p.pos)
			await entra_in_stanza(x, p.pos, i)
		elif c.seg:
			info("Gli Intrusi arrivano dal Corridoio!", "pericolo")
			await risolvi_rumore(k)
		elif not (c.hib and not hib_scoperto):
			c.seg = true
			fx.emit("segnale", {"corr": k, "dove": k})

# ---------- movimento degli Intrusi ----------

func nodi_vicini(n: String) -> Array:
	# n = "s:slot" oppure "c:chiave"
	var l = []
	if n.begins_with("s:"):
		var s = n.substr(2)
		for k in corridoi_di(s):
			l.append("c:" + k)
	else:
		var k = n.substr(2)
		for s in Mappa.estremi(k):
			if stanze.has(s):
				l.append("s:" + s)
	return l

func id_nodo(n: String) -> int:
	if n.begins_with("s:"):
		var s = n.substr(2)
		return stanze[s].num if stanze.has(s) else 999
	return corridoi[n.substr(2)].id

func distanze_da(n0: String) -> Dictionary:
	var dist = {n0: 0}
	var coda = [n0]
	while not coda.is_empty():
		var n: String = coda.pop_front()
		for m in nodi_vicini(n):
			if not dist.has(m):
				dist[m] = dist[n] + 1
				coda.append(m)
	return dist

## personaggio verso cui si muove un intruso dal nodo n (più vicino, poi chi attiva, poi ordine di turno)
func bersaglio_da(n: String, attivatore := -1) -> Dictionary:
	var best = {}
	var dist = distanze_da(n)
	for i in ordine_turno():
		var ns = "s:" + pg[i].pos
		if not dist.has(ns):
			continue
		var d: int = dist[ns]
		if best.is_empty() or d < best.d or (d == best.d and i == attivatore and best.i != attivatore):
			best = {"i": i, "d": d}
	return best

## un passo dal nodo n verso il personaggio i (prima il nodo con ID più basso a parità)
func passo_verso(n: String, i: int, vietati := []) -> String:
	var meta = "s:" + pg[i].pos
	var dm = distanze_da(meta)
	if not dm.has(n):
		return ""
	var opz = nodi_vicini(n).filter(func(m): return dm.has(m) and dm[m] == dm[n] - 1 and not (m in vietati))
	if opz.is_empty():
		return ""
	opz.sort_custom(func(a, b): return id_nodo(a) < id_nodo(b))
	return opz[0]

## sposta un gruppo di intrusi (stesso nodo) di un passo verso il personaggio più vicino
func muovi_gruppo(gruppo: Array, attivatore := -1) -> void:
	if gruppo.is_empty():
		return
	var x0: Dictionary = gruppo[0]
	var n = ("s:" + x0.st) if x0.st != "" else ("c:" + x0.co)
	if x0.st != "" and not pg_in(x0.st).is_empty():
		return
	var b = bersaglio_da(n, attivatore)
	if b.is_empty():
		return
	var pieni = []
	var dest = ""
	while true:
		dest = passo_verso(n, b.i, pieni)
		if dest == "" or not dest.begins_with("c:"):
			break
		if occupazione(dest.substr(2)) < 6:
			break
		pieni.append(dest)
	if dest == "":
		return
	gruppo.sort_custom(func(a, c): return GRANDEZZA[a.t] > GRANDEZZA[c.t])
	if dest.begins_with("s:"):
		var s = dest.substr(2)
		var k: String = x0.co
		if porta_chiusa(k) and corridoi[k].porta_lato == s:
			corridoi[k].porta = "distrutta"
			info("Gli Intrusi sfondano una Porta verso %s." % nome_stanza(s), "pericolo")
			return
		if not pg_in(s).is_empty():
			var x: Dictionary = gruppo[0]
			x.co = ""
			x.st = s
			x.colpi = 0
			controlla_lander_stanza(s)
			await entra_in_stanza(x, s)
		else:
			for x in gruppo:
				x.co = ""
				x.st = s
				x.colpi = 0
			controlla_lander_stanza(s)
	else:
		var k = dest.substr(2)
		var s0: String = x0.st
		if porta_chiusa(k) and corridoi[k].porta_lato == s0:
			corridoi[k].porta = "distrutta"
			info("Gli Intrusi sfondano una Porta.", "pericolo")
			return
		for x in gruppo:
			var peso = 4 if x.t == "regina" else 1
			if occupazione(k) + peso > 6:
				continue
			x.st = ""
			x.co = k
			x.colpi = 0
			corridoi[k].seg = false

## movimento degli Intrusi di un Evento: orientamenti dei corridoi e/o stanze
func movimento_evento(orient: Array, stanze_anche: bool) -> void:
	if not orient.is_empty():
		var lst = ordina_corridoi(corridoi.keys().filter(func(k): return not intrusi_corr(k).is_empty()))
		for k in lst:
			var e = Mappa.estremi(k)
			var o: String = Mappa.ORIENTAMENTO[Mappa.direzione(e[0], e[1])]
			if o in orient:
				await muovi_gruppo(intrusi_corr(k))
	if stanze_anche:
		var ls = ordina_stanze(stanze.keys().filter(func(s): return not intrusi_in(s).is_empty()))
		for s in ls:
			await muovi_gruppo(intrusi_in(s))

## Respingere: l'intruso si allontana da chi lo respinge
func respingi(x: Dictionary, i: int) -> void:
	if not intrusi.has(x):
		return
	var s: String = pg[i].pos
	if x.st == s:
		var op = []
		for k in corridoi_di(s):
			op.append({"id": k, "testo": "Corridoio verso " + (nome_stanza(altro_capo(k, s)) if stanze.has(altro_capo(k, s)) else "zona inesplorata") + Mappa.dove(s, altro_capo(k, s)), "corr": k})
		var k = await scegli_opzione(i, "In quale Corridoio respingi l'Intruso?", op)
		if k == null:
			return
		if porta_chiusa(k) and corridoi[k].porta_lato == s:
			corridoi[k].porta = "distrutta"
			info("L'Intruso respinto sfonda la Porta.")
			return
		var peso = 4 if x.t == "regina" else 1
		if occupazione(k) + peso > 6:
			return
		x.st = ""
		x.co = k
		x.colpi = 0
		corridoi[k].seg = false
		info("%s respinto nel Corridoio." % nome_x(x))
	elif x.co != "":
		var k: String = x.co
		var dest = altro_capo(k, s) if s in Mappa.estremi(k) else ""
		if dest == "":
			# lontano: verso il nodo con ID più basso
			var e = Mappa.estremi(k)
			e = e.filter(func(z): return stanze.has(z))
			e.sort_custom(func(a, b): return stanze[a].num < stanze[b].num)
			dest = e[0] if not e.is_empty() else ""
		if dest == "" or not stanze.has(dest):
			return
		if porta_chiusa(k) and corridoi[k].porta_lato == dest:
			corridoi[k].porta = "distrutta"
			return
		x.co = ""
		x.st = dest
		info("%s respinto in %s." % [nome_x(x), nome_stanza(dest)])
		controlla_lander_stanza(dest)
		var pres = pg_in(dest)
		if not pres.is_empty():
			await attacco(x, pres[0])

func attiva_regina(attivatore := -1) -> void:
	var q = regina_in_gioco()
	if q.is_empty():
		return
	if q.st != "" and not pg_in(q.st).is_empty():
		var pres = pg_in(q.st)
		var t: int = attivatore if attivatore in pres else pres[0]
		info("La Regina si attiva e attacca!", "pericolo")
		fx.emit("regina", {"dove": q.st})
		await attacco(q, t)
	else:
		info("La Regina si attiva e avanza.", "intruso")
		await muovi_gruppo([q], attivatore)

# =====================================================================
#  Combattimento
# =====================================================================

## infligge colpi a un intruso in una stanza (senza tiro); restituisce true se è morto
func infliggi(x: Dictionary, n: int, da_pg := -1) -> bool:
	if not intrusi.has(x):
		return true
	if x.t == "regina":
		await colpi_regina(n, false, da_pg)
		return not intrusi.has(x)
	if x.t == "larva":
		rimuovi_intruso(x)
		return true
	x.colpi += n
	return false

func colpi_regina(n: int, critico: bool, da_pg := -1) -> void:
	if not regina_viva:
		return
	regina_colpi += n
	info("La Regina subisce %d Colpi (%d/5)." % [n, mini(regina_colpi, 5)], "uccisione")
	if regina_colpi >= 5 or critico:
		regina_colpi = 0
		var c = mazzi.regina.pop_front() if not mazzi.regina.is_empty() else null
		if c == null:
			return
		carta.emit(c.img, "Salute della Regina")
		for k in c.scarta:
			if not mazzi.regina.is_empty():
				mazzi.regina.pop_front()
		info("La Regina è ferita! Scarta %d carte Salute in più." % c.scarta, "uccisione")
		var morta: bool = mazzi.regina.is_empty()
		if da_pg >= 0 and eff != null:
			await eff.effetto_salute_regina(c, da_pg)
		if morta:
			regina_viva = false
			var q = regina_in_gioco()
			if not q.is_empty():
				intrusi.erase(q)
			sacca = sacca.filter(func(t): return t.t != "regina")
			info("LA REGINA È MORTA!", "uccisione")

## Sparo contro un intruso nella stanza
func sparo(i: int, a: Dictionary, x: Dictionary, rilancio := false) -> void:
	var p: Dictionary = pg[i]
	if not intrusi.has(x):
		return
	info("%s spara con %s a %s." % [p.nome, a.nome, nome_x(x)])
	fx.emit("sparo", {"pg": i, "arma": a.id, "bersaglio": x.id, "dove": p.pos})
	var extra = 1 if a.id == "auto_shotgun" else 0
	# armi che spendono sempre 1 Munizione/Proiettile per sparare
	if a.id in ["old_six_shooter", "soldier_gun"]:
		spendi_munizioni(p, a)
	if a.id == "scout_rifle" and munizioni_arma(p, a) > 0 and await si_no(i, "Fucile dell'Esploratrice: spendi 1 Munizione per infliggere 2 Colpi in più?"):
		spendi_munizioni(p, a)
		extra += 2
	if x.t == "larva":
		rimuovi_intruso(x)
		return
	if x.t == "regina":
		await colpi_regina(1 + extra, false, i)
	else:
		x.colpi += 1 + extra
	var v = DADO_SPARO[rng.randi_range(0, 7)]
	if not rilancio and a.id == "smart_rifle" and not uav.is_empty() and uav.pos == p.pos and not (v is String and v == "C"):
		var uccide: bool = v is int and x.t != "regina" and int(v) + (1 if ha_ferita(p, "eyes") else 0) <= x.colpi
		if not uccide and await si_no(i, "Fucile intelligente (UAV nella stanza): esce %s. Ritiri il dado?" % str(v)):
			rilancio = true
	if rilancio and not (v is String and v == "C"):
		var v2 = DADO_SPARO[rng.randi_range(0, 7)]
		info("Prendere la mira: si ritira il dado.")
		v = v2
	dado.emit("sparo", v)
	await pausa(0.3)
	var ucciso = false
	if v is String and v == "C" and a.id == "scientist_pistol":
		info("Critico, ma la pistola dello Scienziato spende 1 Munizione invece di uccidere.", "dado")
		spendi_munizioni(p, a)
	elif v is String and v == "C":
		info("Colpo critico!", "dado")
		if x.t == "regina":
			await colpi_regina(0, true, i)
		else:
			rimuovi_intruso(x)
		ucciso = true
	elif v is String and v == "M" and a.id in ["old_six_shooter", "mechanic_sawed_off", "soldier_gun"]:
		info("[proiettili]: con %s è una Ferita mortale!" % a.nome, "dado")
		if x.t == "regina":
			await colpi_regina(0, true, i)
		else:
			rimuovi_intruso(x)
		ucciso = true
	elif v is String and v == "M" and a.id in ["smart_gun", "survivor_favorite"]:
		info("[proiettili]: %s si inceppa." % a.nome, "dado")
		a.guasto = true
	elif v is String and v == "M":
		info("Troppi proiettili sprecati: si spende 1 Munizione.", "dado")
		spendi_munizioni(p, a)
		if eff != null:
			await eff.effetto_arma(i, a, "proiettili", x.st if x.st != "" else p.pos)
	else:
		var val: int = v
		if ha_ferita(p, "eyes"):
			val += 1
		if a.id == "hand_cannon":
			val -= 1
		if a.id == "smart_gun":
			val -= 2
		info("Sparo: %d (Colpi sull'Intruso: %d)." % [val, x.colpi], "dado")
		if x.t != "regina" and val <= x.colpi:
			rimuovi_intruso(x)
			ucciso = true
	if ucciso and a.id == "sentry_smg":
		pesca(i, 1)
		info("Mitraglietta della Sentinella: %s pesca 1 carta." % p.nome)
	if a.id == "pilot_shotgun":
		for y in intrusi_in(p.pos):
			await infliggi(y, 1, i)
		if not intrusi_in(p.pos).is_empty():
			info("Il fucile a pompa del Pilota colpisce tutti gli Intrusi nella stanza.")
	if not ucciso and intrusi.has(x) and a.id == "carbine" and x.t != "regina":
		x.colpi += 1
		info("La carabina infligge 1 Colpo in più.")
	if a.id == "assault_rifle" and intrusi.has(x) and munizioni_arma(p, a) > 0:
		if await si_no(i, "Fucile d'assalto: spendi 1 Munizione per sparare di nuovo?"):
			spendi_munizioni(p, a)
			await sparo(i, a, x)

## Raffica contro un corridoio adiacente
func raffica(i: int, a: Dictionary, k: String, gratis := false) -> void:
	var p: Dictionary = pg[i]
	if a.id == "sniper_rifle" and not gratis:
		if munizioni_arma(p, a) <= 0 or await si_no(i, "Fucile di precisione: invece della Raffica infliggi 1 Colpo nel Corridoio senza spendere Munizioni?"):
			info("%s colpisce nel Corridoio con il fucile di precisione." % p.nome)
			await colpi_corridoio(k, 1, i)
			return
	if not gratis:
		spendi_munizioni(p, a)
	fx.emit("raffica", {"pg": i, "arma": a.id, "corr": k, "dove": p.pos})
	var v = DADO_RAFFICA[rng.randi_range(0, 5)]
	dado.emit("raffica", v)
	await pausa(0.3)
	var speciale = v is String
	var n: int = 4 if speciale else int(v)
	if a.id == "bf_gun" and n == 1:
		n = 2
	if a.id == "sonic_gun" and (n == 3 or n == 4):
		n = 2
	if a.id in ["hand_cannon", "handgun"]:
		n = maxi(0, n - 1)
	if a.id in ["pdw", "xeno_gun"] and speciale:
		n = 1
	if a.id == "old_six_shooter":
		n = 1
	if a.id == "soldier_gun" and n == 1:
		n = 2
	if a.id == "lab_rat_gun" and (n == 3 or n == 4):
		n = 2
	if a.id == "survivor_favorite":
		n += 1
	if speciale and a.id in ["smart_gun", "survivor_favorite"]:
		a.guasto = true
		info("%s si inceppa." % a.nome)
	if speciale and a.id == "xeno_gun" and eff != null:
		await eff.scarta_una_carta(i)
	info("%s spara una Raffica con %s: %d Colpi%s." % [p.nome, a.nome, n, " e [!]" if speciale else ""], "dado")
	await colpi_corridoio(k, n, i)
	if speciale and eff != null:
		await eff.effetto_arma(i, a, "speciale", p.pos)
	if a.id == "gatling" and not gratis and not intrusi_corr(k).is_empty():
		if await si_no(i, "Gatling: sparare una seconda Raffica gratis nello stesso Corridoio?"):
			await raffica(i, a, k, true)

## distribuisce n colpi fra gli intrusi di un corridoio (scelta automatica: prima i più facili da uccidere)
func colpi_corridoio(k: String, n: int, da_pg := -1) -> void:
	var dentro = intrusi_corr(k)
	var ordine = dentro.filter(func(x): return x.t == "adulto") + dentro.filter(func(x): return x.t == "larva") + dentro.filter(func(x): return x.t == "drone")
	for x in ordine:
		if n <= 0:
			break
		if x.t == "drone":
			if n >= 2:
				n -= 2
				rimuovi_intruso(x)
		else:
			n -= 1
			rimuovi_intruso(x)
	var q = regina_in_gioco()
	if n > 0 and not q.is_empty() and q.co == k:
		await colpi_regina(mini(n, 5 - regina_colpi), false, da_pg)

## effetto Granata in un corridoio adiacente: dado Raffica + 2 colpi
func granata(i: int, k: String) -> void:
	var v = DADO_RAFFICA[rng.randi_range(0, 5)]
	dado.emit("raffica", v)
	var n: int = (4 if v is String else int(v)) + 2
	fx.emit("granata", {"pg": i, "corr": k, "dove": pg[i].pos})
	info("%s lancia una Granata: %d Colpi." % [pg[i].nome, n], "dado")
	await colpi_corridoio(k, n, i)

## Corpo a corpo
func corpo_a_corpo(i: int, x: Dictionary, a = null, op_extra := {}) -> void:
	var p: Dictionary = pg[i]
	aggiungi_contaminazione(i, 1)
	if a != null and a.id == "probe_arm" and not a.guasto:
		p.tessuti = p.get("tessuti", 0) + 1
		info("%s preleva 1 Tessuto (%d)." % [p.nome, p.tessuti])
	if not intrusi.has(x) or p.stato != "attivo":
		return
	info("%s attacca in corpo a corpo %s." % [p.nome, nome_x(x)])
	var ucciso = false
	if a != null and a.id == "tactical_hatchet" and not a.guasto:
		info("Accetta tattica: colpo critico!")
		if x.t == "regina":
			await colpi_regina(1, true, i)
		else:
			rimuovi_intruso(x)
			ucciso = true
		await guasta_oggetto(i, a)
	else:
		if x.t == "larva":
			rimuovi_intruso(x)
			return
		if x.t == "regina":
			await colpi_regina(1, false, i)
		else:
			x.colpi += 1
		var v = DADO_SPARO[rng.randi_range(0, 7)]
		dado.emit("sparo", v)
		await pausa(0.3)
		if v is String and v == "C":
			if x.t == "regina":
				await colpi_regina(0, true, i)
			else:
				rimuovi_intruso(x)
				ucciso = true
		elif v is String:
			info("Attacco inefficace.", "dado")
		else:
			var val: int = v + (1 if ha_ferita(p, "eyes") else 0)
			if x.t != "regina" and val <= x.colpi:
				rimuovi_intruso(x)
				ucciso = true
	if not ucciso and intrusi.has(x) and p.stato == "attivo":
		if op_extra.get("gratis", false):
			info("%s schiva la reazione dell'Intruso." % p.nome)
			return
		var arms = armi(p).filter(func(o): return true)
		var op = [{"id": "subisci", "testo": "Subisci la reazione dell'Intruso"}]
		if op_extra.get("scarta_oggetto", false) and not tutti_oggetti(p).is_empty():
			op.append({"id": "oggetto", "testo": "Scarta 1 Oggetto per prevenire l'Attacco"})
		for o in arms:
			op.append({"id": arms.find(o), "testo": "Metti un Malfunzionamento su " + o.nome + (" (si distrugge)" if o.guasto else "")})
		var c = await scegli_opzione(i, "L'Intruso reagisce!", op)
		if str(c) == "oggetto":
			if eff != null:
				await eff.scarta_un_oggetto(i)
		elif c != null and str(c) != "subisci":
			await guasta_oggetto(i, arms[int(c)])
		else:
			await attacco(x, i)

func guasta_oggetto(i: int, o: Dictionary) -> void:
	if o.guasto:
		info("%s si rompe definitivamente." % o.nome)
		scarta_oggetto(i, o)
	else:
		o.guasto = true

# =====================================================================
#  Stanze: incendi, guasti, esplorazione
# =====================================================================

func incendi_in_gioco() -> int:
	var n = 0
	for s in stanze:
		if stanze[s].fuoco:
			n += 1
	return n

func guasti_in_gioco() -> int:
	var n = 0
	for s in stanze:
		if stanze[s].guasto:
			n += 1
	return n

func metti_fuoco(s: String) -> void:
	if not stanze.has(s) or stanze[s].fuoco:
		return
	if incendi_in_gioco() >= 8:
		info("Non ci sono più segnalini Incendio: la Struttura è distrutta dalle fiamme!", "morte")
		distruggi_struttura()
		return
	stanze[s].fuoco = true
	fx.emit("fuoco", {"dove": s})
	info("Incendio in %s." % nome_stanza(s), "pericolo")

func metti_guasto(s: String) -> void:
	if not stanze.has(s) or stanze[s].guasto:
		return
	if def_stanza(stanze[s].def).get("no_guasto", false) or stanze[s].def == "hibernatorium":
		return
	if guasti_in_gioco() >= 8:
		metti_fuoco(s)
		return
	stanze[s].guasto = true
	info("Malfunzionamento in %s." % nome_stanza(s), "pericolo")

func distruggi_struttura() -> void:
	distrutta = true
	for p in pg:
		if p.stato in ["attivo", "ibernato", "lander"]:
			p.stato = "morto"
	intrusi = []
	regina_viva = false
	nido_distrutto = true
	finita_partita = true

func scopri_ibernatorio() -> void:
	if hib_scoperto:
		return
	for k in corridoi_di(Mappa.IBERNATORIO):
		if stanze.has(altro_capo(k, Mappa.IBERNATORIO)):
			hib_scoperto = true
			robot.rivelato = true
			info("L'Ibernatorio è stato scoperto! Il Robot è il %s." % robot.carta.nome)
			return

## sequenza di Esplorazione: k corridoio inesplorato attraversato da i (o dal robot/drone se senza_pg)
func esplora(i: int, k: String, da: String, cauto: bool, con_ingresso := true, muovi_pg := true) -> String:
	var s = altro_capo(k, da)
	var carta = pesca_da("esplorazione")
	var comparsa_xyr := false
	while carta != null and carta.get("xyr", false):
		if await esplorazione_xyr(carta, da) == "comparsa":
			comparsa_xyr = true
		carta = pesca_da("esplorazione")
	if carta != null:
		self.carta.emit(carta.img, "Esplorazione")
	if carta == null:
		return ""
	var tipo: String = Mappa.sezione(s) if carta.tipo == "sez" else "?"
	if pile_stanze[tipo].is_empty():
		tipo = "?"
	if pile_stanze[tipo].is_empty():
		return ""
	var id: String = pile_stanze[tipo].pop_front()
	stanze[s] = nuova_stanza(id, stanze.size() + 1)
	info("Esplorazione: viene scoperta %s." % nome_stanza(s), "esplora")
	var nuovi = {}
	for d in carta.corr:
		var v = Mappa.vicina(s, d)
		if v == "" or stanze.has(v):
			continue
		var kk = piazza_corridoio(s, v)
		if kk != "":
			nuovi[d] = kk
	for d in carta.rumore:
		if nuovi.has(d):
			segna_esplorazione(nuovi[d], carta, d)
	for t in carta.stanza:
		if t == "guasto":
			metti_guasto(s)
		elif t == "incendio":
			metti_fuoco(s)
	scopri_ibernatorio()
	if carta.get("cultista", false) and ha_computer(s):
		await piazza_neo("X", s, false)
	if muovi_pg and i >= 0:
		pg[i].pos = s
		if cauto and not def_stanza(id).get("no_sicurezza", false) and stanze[s].sic < 3:
			stanze[s].sic += 1
	if "rimuovi" in carta.ingresso:
		pass
	else:
		scarti.esplorazione.append(carta)
	cambiato.emit()
	await pausa(0.3)
	if con_ingresso and i >= 0 and muovi_pg:
		var ignora_pericolo = false
		for o in tutti_oggetti(pg[i]):
			if o.id == "combat_motion_tracker":
				ignora_pericolo = true
		for e in carta.ingresso:
			if pg[i].stato != "attivo":
				break
			match e:
				"chiudi_porte":
					for kk in corridoi_di(s):
						if corridoi[kk].porta_slot and corridoi[kk].porta != "distrutta":
							corridoi[kk].porta = "chiusa"
					info("Le Porte attorno alla stanza si chiudono.")
				"pericolo":
					if ignora_pericolo:
						info("Il rilevatore di movimento evita il Pericolo.")
					else:
						await pericolo(i)
				"neo_B", "neo_C", "neo_D", "neo_E":
					await piazza_neo(e.substr(4), k, true)
					await piazza_neo(e.substr(4), k, true)
					await piazza_neo("A", k, true)
				"adulti2", "adulti3", "adulti4":
					for n in int(e.substr(6)):
						await piazza_intruso("adulto", k, true)
				"rumore":
					await tiro_rumore(i)
	if comparsa_xyr:
		await dopo_esplorazione_xyr(s)
	return s

# =====================================================================
#  Movimento dei personaggi
# =====================================================================

func puo_attraversare(i: int, k: String) -> bool:
	var c: Dictionary = corridoi[k]
	if c.porta == "chiusa":
		return false
	var s: String = pg[i].pos
	var o = altro_capo(k, s)
	if o == Mappa.IBERNATORIO and not hib_scoperto:
		return false
	return true

## Movimento completo: attacchi di opportunità, poi spostamento o esplorazione, poi Rumore
## op: {cauto, no_rumore, no_opportunita, previeni (n attacchi prevenuti), insieme (altro pg)}
func muovi(i: int, k: String, op := {}) -> void:
	var p: Dictionary = pg[i]
	var da: String = p.pos
	var dest = altro_capo(k, da)
	if OS.has_environment("DIAG_UMANI"):
		print("DIAGU R%d p%d sez=%s nuova=%d cauto=%d soli=%d" % [round, i, Mappa.sezione(dest), 0 if stanze.has(dest) else 1, 1 if op.get("cauto", false) else 0, 1 if pg_in(da).size() <= 1 else 0])
	movimento_dest = dest
	if not op.get("no_opportunita", false) and not OS.has_environment("DIAG_NOOPP"):
		var att = intrusi_in(da) + intrusi_corr(k)
		if OS.has_environment("DIAG_OPP") and not att.is_empty():
			print("DIAGOPP stanza=%d corr=%d ia=%s salute=%d" % [intrusi_in(da).size(), intrusi_corr(k).size(), str(pg[i].ia), pg[i].salute])
		att.sort_custom(func(a, b): return GRANDEZZA[a.t] > GRANDEZZA[b.t])
		var prev: int = op.get("previeni", 0)
		var n = 0
		for x in att:
			if n >= 3 or p.stato != "attivo":
				break
			n += 1
			if prev > 0:
				prev -= 1
				info("Attacco di opportunità evitato.")
				continue
			if op.get("previeni_tutti", false):
				continue
			info("Attacco di opportunità!", "pericolo")
			await attacco(x, i)
			if p.pos != da:
				movimento_dest = ""
				return
	movimento_dest = ""
	if p.stato != "attivo":
		return
	var compagno: int = op.get("insieme", -1)
	if stanze.has(dest):
		p.pos = dest
		if compagno >= 0 and pg[compagno].stato == "attivo":
			pg[compagno].pos = dest
		info("%s si sposta in %s." % [p.nome, nome_stanza(dest)])
		fx.emit("passi", {"pg": i, "da": da, "a": dest})
		if op.get("cauto", false) and not def_stanza(stanze[dest].def).get("no_sicurezza", false) and stanze[dest].sic < 3 and intrusi_in(dest).is_empty():
			stanze[dest].sic += 1
		controlla_robot_reattore()
		await pausa(0.55)
		if not intrusi_in(dest).is_empty():
			pass
		if not op.get("no_rumore", false):
			await tiro_rumore(i)
	else:
		await esplora(i, k, da, op.get("cauto", false))
		if compagno >= 0 and pg[compagno].stato == "attivo":
			pg[compagno].pos = p.pos

func controlla_robot_reattore() -> void:
	if stanze.has(robot.pos) and stanze[robot.pos].def == "reactor":
		robot_in_reattore_mai = true

# =====================================================================
#  Fine del turno, del round, della partita
# =====================================================================

func fine_turno(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.stato != "attivo":
		return
	var sez = Mappa.sezione(p.pos)
	if not supporto_attivo(sez):
		perdi_ossigeno(i, 1)
	elif p.soffoca:
		p.soffoca = false
	var tec_vitale: bool = p.armatura != null and p.armatura.get("id", "") == "xyr_life" and not p.armatura.get("guasto", false)
	if p.stato == "attivo" and stanze.has(p.pos) and stanze[p.pos].fuoco and not tec_vitale:
		info("%s è nell'incendio." % p.nome, "pericolo")
		perdi_salute(i, 1)

func controlla_fine() -> bool:
	if finita_partita:
		return true
	for p in pg:
		if p.stato == "attivo" or p.stato == "lander":
			return false
	finita_partita = true
	return true

## punteggio e vincitori
func calcola_esito() -> Dictionary:
	var vivi = []
	for p in pg:
		if p.stato in ["fuggito", "ibernato"]:
			vivi.append(p.i)
	# procedure finali
	for i in vivi.duplicate():
		var p: Dictionary = pg[i]
		if sang():
			if not schiusa_finale_sang(p):
				vivi.erase(i)
			continue
		if not p.larva:
			var tutte: Array = p.mazzo + p.scarti + p.mano
			for c in tutte:
				if c.k == "contam" and c.infetta:
					p.larva = true
					info("%s scopre di essere infetto!" % p.nome, "morte")
					break
		if p.larva:
			aggiungi_contaminazione(i, 1)
			var tutte: Array = p.mazzo + p.scarti + p.mano
			mescola(tutte)
			var prese = tutte.slice(0, 4)
			var schiude = prese.any(func(c): return c.k == "contam")
			if schiude:
				p.stato = "morto"
				info("La Larva si schiude: %s muore." % p.nome, "morte")
				vivi.erase(i)
			else:
				info("%s sopravvive all'infezione." % p.nome)
	var vincitori = []
	var ragioni = {}
	if modo == "coop":
		var ok = not vivi.is_empty() and compiti.all(func(c): return eff.condizione_compito(c))
		for i in vivi:
			if ok:
				vincitori.append(i)
		esito = {"coop": true, "vinto": ok, "vivi": vivi, "vincitori": vincitori}
		return esito
	for i in vivi:
		var p: Dictionary = pg[i]
		var o: Dictionary = p.obiettivi[p.scelto] if p.scelto >= 0 else p.obiettivi[0]
		if p.scelto < 0:
			# sceglie ora quello più conveniente
			var ok0: bool = eff.condizione_obiettivo(i, p.obiettivi[0], vivi)
			var ok1: bool = eff.condizione_obiettivo(i, p.obiettivi[1], vivi)
			o = p.obiettivi[1] if (ok1 and not ok0) else p.obiettivi[0]
		var ok: bool = eff.condizione_obiettivo(i, o, vivi)
		ragioni[i] = o.nome
		if ok:
			vincitori.append(i)
	esito = {"coop": false, "vivi": vivi, "vincitori": vincitori, "obiettivi": ragioni}
	return esito

# =====================================================================
#  Stato per la rete (tavolo -> schermi dei giocatori online)
# =====================================================================

const VARS_VISTA := ["modo", "round", "lander_round", "lander", "auto_round", "auto_rimossa", "aa", "aa_rimossi",
	"supporto", "supporto_rimosso", "hib_attivo", "hib_scoperto", "reattore_spento", "distrutta", "stanze", "corridoi",
	"intrusi", "regina_viva", "regina_colpi", "uova", "nido_distrutto", "robot", "obiettivo_track", "compiti",
	"primo", "corrente", "fase", "uova_fuori", "dati_fuori", "finita_partita", "esito", "limiti", "uav", "lander_stanza", "razza"]

## fotografia dello stato che serve per disegnare il tavolo (senza i mazzi nascosti)
func stato_vista() -> Dictionary:
	var d = {}
	for k in VARS_VISTA:
		d[k] = get(k)
	var l = []
	for p in pg:
		var q: Dictionary = p.duplicate()
		q.mazzo = p.mazzo.map(func(_c): return 0)
		l.append(q)
	d.pg = l
	d.diario = diario.slice(maxi(0, diario.size() - 40))
	return d

func carica_vista(d: Dictionary) -> void:
	for k in d:
		if k in VARS_VISTA or k == "pg" or k == "diario":
			set(k, interi(d[k]))

## JSON trasforma gli interi in decimali: li riporta interi
static func interi(x):
	if x is float and x == floorf(x) and absf(x) < 1e15:
		return int(x)
	if x is Array:
		return x.map(func(y): return interi(y))
	if x is Dictionary:
		var o = {}
		for k in x:
			o[k] = interi(x[k])
		return o
	return x
