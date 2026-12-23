class_name IA
extends RefCounted
## Personaggi del computer: sceglie le azioni e risponde alle domande del motore.
## Strategia: sopravvivere, esplorare, completare il compito/obiettivo e fuggire in tempo.

var piano = {}        # i -> {"corr": chiave del corridoio scelto, "meta": stanza}
var cercate = {}      # stanze già perquisite da ciascuno
var tieni_cerca := false   # durante l'apertura la carta Perquisizione non si scarta per pagare
var livello = 2
var esplorate = {}
var prova_carte = false     # solo per le prove automatiche: gioca spesso carte a caso per provarne gli effetti
var pianifica = true        # guarda avanti simulando le azioni possibili (le copie usate nelle simulazioni no)
var budget_ms = 800         # tempo massimo per decidere un'azione
var simulazioni = 3         # simulazioni per ogni azione candidata
var solo_fuga = false       # prove: ignora i lavori e pensa solo a fuggire
var opz := {}               # parametri di prova (tests/sim.gd x_nome=valore)
var vietate := {}           # i -> scelte fallite in questo turno (non si riprovano)
var incarichi := {}         # lavoro -> personaggio che se ne occupa (stabile fra le decisioni)
var _r = null               # partita e personaggio della decisione in corso (per _mossa)
var _i := -1
var turni := {}             # i -> [round, turni giocati nel round]
var statistiche = {"decisioni": 0, "simulazioni": 0, "cambi": 0}
var attese := {}            # i:round -> volte che ha aspettato la scorta
var ritorno := {}           # i -> {da, round}: stanza a cui tornare dopo una sortita
var ultimo_ritardo := -9    # round dell'ultimo ritardo del Lander (niente ping-pong con chi lo anticipa)

func _corr_verso(r, i: int, meta: String) -> String:
	## primo corridoio da attraversare per raggiungere la stanza meta, lungo il percorso meno rischioso
	var d: Dictionary = _percorsi(r, i)
	if not d.p.has(meta) or meta == r.pg[i].pos:
		return ""
	var s = meta
	while d.p[s] != r.pg[i].pos:
		s = d.p[s]
	return d.k[s]

## percorsi pesati sul rischio (Dijkstra sulle stanze scoperte):
## Intrusi nei corridoi (attacchi di opportunità), stanze con Intrusi o Incendi, Rumori
var _oriz := 1               # round simulati oltre quello in corso
var _ms_sim := 0.0           # durata media di una simulazione (ms)
var modi := {}              # i -> 1 ambizioso / 0 prudente: lo sceglie il pianificatore, turno per turno

## quanto il personaggio i insegue missione e obiettivo (1) o pensa solo a sopravvivere (0)
func _imp(i: int) -> int:
	return modi.get(i, opz.get("impegno", 1))

var _cp := {}                # cache dei percorsi per la decisione in corso (la situazione non cambia mentre si decide)

func _percorsi(r, i: int) -> Dictionary:
	var ck := "%d:%d" % [r.get_instance_id(), i]
	if _cp.has(ck):
		return _cp[ck]
	var d0 := _percorsi_calcola(r, i)
	_cp[ck] = d0
	return d0

func _percorsi_calcola(r, i: int) -> Dictionary:
	var da: String = r.pg[i].pos
	var c := {da: 0.0}
	var prec := {da: ""}
	var kk := {da: ""}
	var passi := {da: 0}
	var fatti := {}
	var uscita := 4.0 * mini(r.intrusi_in(da).size(), 3) if r.stanze.has(da) else 0.0
	while true:
		var s := ""
		var bc := 1e9
		for x in c:
			if not fatti.has(x) and c[x] < bc:
				bc = c[x]
				s = x
		if s == "":
			break
		fatti[s] = true
		if s != da and not r.intrusi_in(s).is_empty():
			continue   # non si attraversa una stanza con Intrusi
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if not r.stanze.has(o) or fatti.has(o):
				continue
			if o == Mappa.IBERNATORIO and not r.hib_scoperto:
				continue
			var porta_extra := 0.0
			if r.porta_chiusa(k):
				if opz.get("porte_apri", 1) == 0 or not _puo_aprire(r, i):
					continue
				porta_extra = 3.0
			var costo: float = 1.0 + porta_extra + float(opz.get("peso_corr", 4.5)) * mini(r.intrusi_corr(k).size(), 3)
			if s == da:
				costo += uscita
			if r.corridoi[k].seg:
				costo += 0.4
			var n_o: int = r.intrusi_in(o).size()
			if n_o > 0:
				costo += 5.0 + 3.0 * n_o
			if r.stanze[o].fuoco:
				costo += 3.0
			var v: float = c[s] + costo
			if not c.has(o) or v < c[o]:
				c[o] = v
				prec[o] = s
				kk[o] = k
				passi[o] = passi[s] + 1
	return {"c": c, "p": prec, "k": kk, "n": passi}

func _costo_verso(r, i: int, meta: String) -> float:
	var d: Dictionary = _percorsi(r, i)
	return d.c.get(meta, 99.0)

func _distanza(r, i: int, meta: String) -> int:
	var da: String = r.pg[i].pos
	var dist = {da: 0}
	var coda = [da]
	while not coda.is_empty():
		var s: String = coda.pop_front()
		if s == meta:
			return dist[s]
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if r.stanze.has(o) and not dist.has(o) and not r.porta_chiusa(k):
				dist[o] = dist[s] + 1
				coda.append(o)
	return 99

func _stanza_def(r, id: String) -> String:
	for s in r.stanze:
		if r.stanze[s].def == id and r.stanza_scoperta(s):
			return s
	return ""

## corridoio inesplorato più vicino (in passi) e da quale stanza
func _esplorazione(r, i: int) -> Dictionary:
	var da: String = r.pg[i].pos
	var dist = {da: 0}
	var coda = [da]
	var best = {}
	while not coda.is_empty():
		var s: String = coda.pop_front()
		for k in r.corridoi_di(s):
			var o: String = r.altro_capo(k, s)
			if r.porta_chiusa(k):
				continue
			if not r.stanze.has(o):
				var punti: int = dist[s] * 10 + (0 if r.intrusi_corr(k).is_empty() else 25) + (5 if r.corridoi[k].seg else 0)
				if best.is_empty() or punti < best.p:
					best = {"stanza": s, "corr": k, "p": punti}
			elif not dist.has(o) and not (o == Mappa.IBERNATORIO and not r.hib_scoperto) and r.intrusi_in(o).is_empty():
				dist[o] = dist[s] + 1
				coda.append(o)
	return best

func _meta_fuga(r, i: int) -> String:
	var p: Dictionary = r.pg[i]
	var opz = []
	var nav = _stanza_def(r, "escape_shuttle")
	if nav != "" and not r.stanze[nav].guasto:
		opz.append(nav)
	if r.hib_attivo and r.hib_scoperto:
		opz.append(Mappa.IBERNATORIO)
	if r.lander == "atterrato" or (r.lander == "volo" and r.lander_round - r.round <= 2 and not r.aa[0]):
		opz.append(r.lander_stanza)
	var best = ""
	var bd = 99
	for s in opz:
		var d = _distanza(r, i, s)
		if d < bd:
			bd = d
			best = s
	return best

func _deve_fuggire(r, i: int) -> bool:
	var p: Dictionary = r.pg[i]
	if r.round >= 7:
		return true
	var meta = _meta_fuga(r, i)
	if meta == "":
		return r.round >= 3 and _stanza_def(r, "lsc_c") != ""
	if r.hib_attivo and r.round >= 5:
		return true
	if r.round >= 4 and _distanza(r, i, meta) >= 3:
		return true
	if r.stato_salute(p) != "sano" or p.ferite.size() >= 1:
		return true
	if r.auto_round >= 0 and r.auto_round - r.round <= 4:
		return true
	return false

func _meta_obiettivo(r, i: int) -> String:
	## stanza utile per il compito/obiettivo, se scoperta
	var p: Dictionary = r.pg[i]
	var conds = []
	for c in r.compiti:
		conds.append_array(c.cond)
	if r.modo != "coop" and p.scelto >= 0:
		conds.append(p.obiettivi[p.scelto].cond)
	for c in conds:
		match c:
			"reattore_spento":
				if not r.reattore_spento:
					var s = _stanza_def(r, "reactor")
					if s != "":
						return s
			"ibernatorio_attivo":
				if not r.hib_attivo:
					var s = _stanza_def(r, "lsc_c")
					if s != "":
						return s
			"dati_fuori", "dati_lander", "dati_supporto_off", "unico_dati":
				if not p.dati:
					var s = _stanza_def(r, "server")
					if s != "":
						return s
			"nido_distrutto", "uovo_fuori", "uova_fuori2", "uovo":
				if not r.nido_distrutto and p.uova == 0:
					var s = _stanza_def(r, "nest")
					if s != "":
						return s
	return ""

# =====================================================================
#  Strategia: lavori della squadra (compiti, obiettivo, preparare la fuga),
#  assegnati al personaggio più vicino; chi non ha lavori pensa a fuggire
# =====================================================================

const SQUADRA := ["aa", "lsvA", "spegni", "hib", "esploraB_aa", "esploraLSA", "giro_sq"]
const STANZA_COND := {"reattore_spento": "reactor", "ibernatorio_attivo": "lsc_c", "nido_distrutto": "nest"}

func _lander_sicuro(r) -> bool:
	if r.lander == "atterrato":
		return true
	return r.lander == "volo" and (r.aa_rimossi or (r.aa_visto and not r.aa[0]))

func _lander_possibile(r) -> bool:
	return r.lander == "atterrato" or (r.lander == "volo" and (r.aa_rimossi or not r.aa_visto or not r.aa[0]))

## condizioni ancora da soddisfare che interessano il personaggio i (in coop: la squadra)
func _condizioni(r, i: int) -> Array:
	var conds := []
	var coop: bool = r.modo == "coop"
	var p: Dictionary = r.pg[i]
	var ob := {}
	if not coop and not p.obiettivi.is_empty():
		ob = _obiettivo_mira(r, i)
	if coop or ob.get("cond", "") == "compito":
		for c in r.compiti:
			if r.condizione_compito(c):
				continue
			for x in c.get("cond", []):
				if not r.cond(x) and x not in conds:
					conds.append(x)
	if not ob.is_empty() and ob.cond not in conds:
		conds.append(ob.cond)
	return conds

## difficoltà di una condizione (stima: quanto costa realizzarla)
const DIFF_COND := {"stanze_A": 2, "no_inesplorati_A": 2, "struttura_intatta": 0, "stanze_B": 4,
	"dati_fuori": 3, "dati_lander": 3, "via_rinforzata": 5, "ibernatorio_attivo": 6, "supporto_tutto_on": 6,
	"reattore_spento": 8, "stanze_C": 9, "regina_morta": 9, "uova_fuori2": 10, "uovo_fuori": 8,
	"robot_reattore": 10, "nido_distrutto": 9}

func _tutte_scoperte(r, z: String) -> bool:
	return not r.corridoi.keys().any(func(k): return r.inesplorato(k) and z in r.sezioni_corr(k))

## l'obiettivo a cui il personaggio lavora: quello scelto, altrimenti il più fattibile dei due
func _obiettivo_mira(r, i: int) -> Dictionary:
	var p: Dictionary = r.pg[i]
	if p.obiettivi.is_empty():
		return {}
	if p.scelto >= 0:
		return p.obiettivi[p.scelto]
	if opz.get("mira", 1) == 0:
		return {}
	var vivi: Array = r.pg.filter(func(q): return q.stato != "morto").map(func(q): return q.i)
	var best := {}
	var bv := -1e9
	for o in p.obiettivi:
		var v := _fattibilita(r, i, o, vivi)
		if v > bv:
			bv = v
			best = o
	return best

func _costo_compito(r) -> float:
	var c := 0.0
	for t in r.compiti:
		if r.condizione_compito(t):
			continue
		for x in t.get("cond", []):
			if not r.cond(x):
				c += DIFF_COND.get(x, 6)
	return c

func _fattibilita(r, i: int, o: Dictionary, vivi: Array) -> float:
	var cnd: String = o.get("cond", "")
	var passivo: bool = cnd in ["unico", "no_compito", "nessuno_lander", "preferiti"] or cnd.begins_with("giocatore")
	if not passivo and r.condizione_obiettivo(i, o, vivi):
		return 100.0
	# impegno: gli obiettivi che chiedono di agire si perseguono davvero (non si ripiega su quelli passivi)
	if _imp(i) == 1:
		match cnd:
			"compito":
				return 80.0 - minf(_costo_compito(r), 20.0)
			"regina_morta":
				return 62.0 if r.regina_viva else 0.0
			"dati_fuori", "dati_lander", "dati_supporto_off", "unico_dati":
				return 60.0
			"nido_distrutto":
				return 55.0
			"uovo":
				return 50.0
			"fuggiti_contam3":
				return 25.0
	match cnd:
		"compito":
			return 50.0 - 5.0 * _costo_compito(r) + float(opz.get("pref_compito", 20))
		"no_compito":
			return 10.0 + 2.0 * minf(_costo_compito(r), 12.0)
		"preferiti":
			return 30.0
		"unico", "unico_dati":
			return 12.0
		"nessuno_lander":
			return 10.0
		"regina_morta", "nido_distrutto":
			return 50.0 - 5.0 * DIFF_COND[cnd]
		"uovo":
			return 0.0
		"dati_supporto_off":
			return 15.0
		"fuggiti_contam3":
			return 8.0
	if cnd.begins_with("giocatore"):
		return 15.0 if cnd != "giocatore_%d" % (i + 1) else 0.0
	return 5.0

## chi trasporta Dati/Uova che devono uscire con un certo mezzo
func _portatori(r, i: int, conds: Array) -> Dictionary:
	var dati := -1
	var uovo := -1
	for q in r.pg:
		if q.stato != "attivo" and q.stato != "lander":
			continue
		if r.modo != "coop" and q.i != i:
			continue
		if q.dati and dati < 0:
			dati = q.i
		if q.uova > 0 and uovo < 0:
			uovo = q.i
	return {"dati": dati, "uovo": uovo}

## lista dei lavori: {"id", "stanza", "uso", "corr" (esplorazione), "chi" (solo quel personaggio), "prio"}
func _lavori(r, i: int) -> Array:
	var l := []
	var conds := [] if solo_fuga else _condizioni(r, i)
	var port := _portatori(r, i, conds)
	var coop: bool = r.modo == "coop"
	var esplora_sez := {}
	var tconds := _condizioni_compito(r, i)
	for c in conds:
		var n0 := l.size()
		var k0 := esplora_sez.keys()
		_lavori_cond(r, i, c, port, esplora_sez, l)
		if c in tconds:
			for w in l.slice(n0):
				w["compito"] = true
			for z in esplora_sez:
				if not z in k0:
					esplora_sez[z] = "c"
	return _lavori_resto(r, i, l, esplora_sez, tconds)

## condizioni del compito della missione che interessano i (in coop tutte)
func _condizioni_compito(r, i: int) -> Array:
	var out := []
	if r.modo != "coop" and _obiettivo_mira(r, i).get("cond", "") != "compito":
		return out
	for c in r.compiti:
		if r.condizione_compito(c):
			continue
		for x in c.get("cond", []):
			if not r.cond(x) and x not in out:
				out.append(x)
	return out

func _lavori_cond(r, i: int, c: String, port: Dictionary, esplora_sez: Dictionary, l: Array) -> void:
		match c:
			"reattore_spento", "ibernatorio_attivo", "nido_distrutto":
				var s := _stanza_def(r, STANZA_COND[c])
				if s != "":
					l.append({"id": c, "stanza": s, "uso": "hib" if c == "ibernatorio_attivo" else "", "prio": 2})
				else:
					esplora_sez["C"] = true
			"dati_lander", "dati_fuori", "unico_dati", "dati_supporto_off", "escort_dati":
				if port.dati < 0:
					var s := _stanza_def(r, "server")
					if s != "":
						l.append({"id": "dati", "stanza": s, "uso": "dati", "prio": 3})
					else:
						esplora_sez["B"] = true
			"uovo_fuori", "uova_fuori2", "uovo":
				if port.uovo < 0 and not r.nido_distrutto:
					var s := _stanza_def(r, "nest")
					if s != "":
						l.append({"id": "uovo", "stanza": s, "uso": "", "prio": 3})
					else:
						esplora_sez["C"] = true
			"regina_morta":
				if _imp(i) == 1 and r.regina_viva:
					for x in r.intrusi:
						if x.t != "regina":
							continue
						var dove: String = x.st
						if dove == "" and x.co != "":
							# la Regina è in un Corridoio: ci si piazza in una stanza ai suoi capi per sparare la raffica
							for e in Mappa.estremi(x.co):
								if r.stanze.has(e):
									dove = e
									break
						if dove != "" and r.stanze.has(dove):
							l.append({"id": "caccia", "stanza": dove, "uso": "", "prio": 2})
			"stanze_A", "stanze_B", "stanze_C":
				esplora_sez[c.substr(7, 1)] = true
			"no_inesplorati_A":
				esplora_sez["A"] = true
			"supporto_tutto_on":
				for z in ["A", "B", "C"]:
					if not r.supporto[z]:
						var s := _stanza_def(r, "lsc_" + z.to_lower())
						if s != "":
							l.append({"id": "lsv" + z, "stanza": s, "uso": "lsv", "prio": 1})
						else:
							esplora_sez[z] = true

func _lavori_resto(r, i: int, l: Array, esplora_sez: Dictionary, tconds: Array) -> Array:
	var coop: bool = r.modo == "coop"
	# preparare la fuga: controllare l'Antiaereo prima dell'arrivo del Lander
	if r.lander == "volo" and not r.aa_rimossi and not r.aa_visto and r.round < r.lander_round:
		var s := _stanza_def(r, "lsc_b")
		if s != "":
			l.append({"id": "aa", "stanza": s, "uso": "aa", "prio": 2, "max": 9.0})
		elif (opz.get("aa", 0) >= 1 or (not r.regina_viva and opz.get("dopo_regina", 0) == 1) or (opz.get("siepe", 0) > 0 and r.round >= opz.get("siepe", 0))) and r.round <= 9:
			var e := _esplorazione_sez(r, i, "B")
			if not e.is_empty():
				l.append({"id": "esploraB_aa", "stanza": e.stanza, "corr": e.corr, "prio": 1, "max": 7.0})
	# Incendio nella Zona d'atterraggio: spegnerlo dal Controllo supporto vitale A
	if r.stanze.has(r.lander_stanza) and r.stanze[r.lander_stanza].fuoco and r.lander in ["volo", "atterrato"]:
		var s := _stanza_def(r, "lsc_a")
		if s != "":
			l.append({"id": "spegni", "stanza": s, "uso": "fuoco", "prio": 2, "max": 8.0})
	# Supporto vitale A (la Sezione del Lander): niente ossigeno sprecato nell'attesa
	if not r.supporto_rimosso and not r.supporto.A:
		var s := _stanza_def(r, "lsc_a")
		if s != "":
			l.append({"id": "lsvA", "stanza": s, "uso": "lsv", "prio": opz.get("prio_lsa", 1), "max": opz.get("max_lsa", 6)})
		elif r.round <= opz.get("cerca_lsa", 0) and not _tutte_scoperte(r, "A"):
			# il Controllo supporto vitale A non è ancora scoperto: lo si cerca nella Sezione A
			var e := _esplorazione_sez(r, i, "A")
			if not e.is_empty():
				l.append({"id": "esploraLSA", "stanza": e.stanza, "corr": e.corr, "prio": 1, "max": 5.0})
	# accendere l'Ibernatorio se non c'è un'altra via sicura
	var navetta := _stanza_def(r, "escape_shuttle")
	var altra_via: bool = (navetta != "" and not r.stanze[navetta].guasto) or _lander_possibile(r)
	if not r.hib_attivo and not altra_via and r.round >= 2 and r.auto_round < 0:
		var s := _stanza_def(r, "lsc_c")
		if s != "":
			l.append({"id": "hib", "stanza": s, "uso": "hib", "prio": 2})
		else:
			esplora_sez["C"] = true
	if not altra_via and navetta == "" and not r.hib_attivo:
		esplora_sez["C"] = true
	# con la Regina morta la pressione cala: ci si procura una seconda via di fuga
	var riserva := {}
	if not r.regina_viva and opz.get("dopo_regina", 0) == 1 and not _lander_sicuro(r) and (navetta == "" or r.stanze[navetta].guasto) and not r.hib_attivo:
		var lc := _stanza_def(r, "lsc_c")
		if lc != "" and r.auto_round < 0:
			l.append({"id": "hib", "stanza": lc, "uso": "hib", "prio": 2})
		else:
			riserva["C"] = true
	# esplorazione mirata (un'esplorazione costa cara: Rumore, nuovi Intrusi)
	var esp: int = opz.get("esp", 1)
	if esp == 0 or (esp == 2 and r.round > 6):
		esplora_sez = {}
	# la Sezione C è lontana e quasi sempre mortale: per i compiti non ci si va a cercare stanze
	if opz.get("no_c", 1) == 1 and _imp(i) == 0 and not (opz.get("c_compito", 0) == 1 and str(esplora_sez.get("C", "")) == "c"):
		esplora_sez.erase("C")
	for z in riserva:
		esplora_sez[z] = true
	# come i giocatori veri: le uscite si vanno a cercare (Navetta in Sezione C, Ibernatorio dal Controllo C)
	var cv: int = opz.get("cerca_vie", 0)
	if cv > 0 and r.round >= cv and r.round <= opz.get("cerca_vie_fino", 7) and _stanza_def(r, "escape_shuttle") == "" and not r.hib_attivo:
		var pv: Dictionary = r.pg[i]
		# non tutti: solo i primi «cerca_vie_n» personaggi vivi vanno a cercare l'uscita
		var corridori: Array = []
		for j9 in r.pg.size():
			if r.pg[j9].stato == "attivo" and corridori.size() < opz.get("cerca_vie_n", 99):
				corridori.append(j9)
		if i in corridori and r.stato_salute(pv) != "pesante" and pv.ferite.size() < 2 and not pv.larva:
			if _tutte_scoperte(r, "B") or opz.get("cerca_vie_b", 1) == 0:
				esplora_sez["C"] = true
			else:
				esplora_sez["B"] = true
				esplora_sez["C"] = true
	# senza lavori per l'obiettivo, nei primi round si esplora comunque (oggetti, stanze utili)
	if esplora_sez.is_empty() and not solo_fuga and r.round <= opz.get("giro", 0) and r.modo != "coop":
		var pz: Dictionary = r.pg[i]
		var gia: int = esplorate.get("%d:%d" % [i, r.round], 0)
		var carte_ok: bool = r.carte_pagabili(pz).size() >= opz.get("giro_carte", 4)
		var giro_n: int = opz.get("giro_n", 1)
		# il primo round è il più tranquillo (niente Regina nella sacca): i giocatori veri lo usano per esplorare
		if r.round <= opz.get("r1_fino", 1) and opz.get("r1_n", 0) > 0:
			giro_n = opz.get("r1_n", 0)
			carte_ok = r.carte_pagabili(pz).size() >= opz.get("r1_carte", 2)
		if r.stato_salute(pz) == "sano" and pz.ferite.is_empty() and not pz.larva and gia < giro_n and carte_ok:
			for z in ["A", "B"]:
				var e0 := _esplorazione_sez(r, i, z)
				if not e0.is_empty():
					l.append({"id": "giro" if opz.get("giro_sq", 1) == 0 else "giro_sq", "stanza": e0.stanza, "corr": e0.corr, "prio": 0, "max": 6.0})
					break
	for z in esplora_sez:
		var e := _esplorazione_sez(r, i, z)
		if not e.is_empty():
			var we := {"id": "esplora" + z, "stanza": e.stanza, "corr": e.corr, "prio": 1}
			if str(esplora_sez[z]) == "c":
				we["compito"] = true
			l.append(we)
	return l

## corridoio inesplorato verso la Sezione z (dal punto di vista di i), raggiungibile in sicurezza
func _esplorazione_sez(r, i: int, z: String) -> Dictionary:
	var d: Dictionary = _percorsi(r, i)
	var best := {}
	var bv := 1e9
	for s in d.c:
		if s != r.pg[i].pos and not r.intrusi_in(s).is_empty():
			continue
		for k in r.corridoi_di(s):
			if r.porta_chiusa(k):
				continue
			var o: String = r.altro_capo(k, s)
			if r.stanze.has(o) or (r.corridoi[k].get("hib", false) and not r.hib_scoperto):
				continue
			var v: float = d.c[s] + 1.0 + 4.5 * mini(r.intrusi_corr(k).size(), 3) + (opz.get("peso_seg", 6.0) if r.corridoi[k].seg else 0.0)
			if r.stanze[s].fuoco:
				v += 3.0   # si esplora volentieri da una stanza senza Incendio
			if Mappa.sezione(o) != z:
				if Mappa.sezione(o) == "C" and opz.get("evita_c", 1) == 1:
					continue   # la Sezione C non si esplora per sbaglio
				v += 6.0
			if v < bv:
				bv = v
				best = {"stanza": s, "corr": k, "c": v}
	return best

## assegna i lavori ai personaggi (il più vicino per ogni lavoro); risultato: i -> lavoro
func _assegna(r, i: int) -> Dictionary:
	var lav := _lavori(r, i)
	var att := []
	# i lavori per la fuga (Antiaereo, Supporto vitale, Incendio, Ibernatorio) sono di squadra
	# anche in semicooperativa; quelli per gli obiettivi sono personali
	for q in r.pg:
		if q.stato == "attivo" and (r.modo == "coop" or q.i == i or q.ia):
			att.append(q.i)
	var squadra_compito := []
	if r.modo != "coop":
		for q in r.pg:
			if q.stato == "attivo" and (q.i == i or q.ia) and _obiettivo_mira(r, q.i).get("cond", "") == "compito":
				squadra_compito.append(q.i)
		for w in lav:
			if w.get("compito", false) and opz.get("sq_compito", 1) == 1 and i in squadra_compito:
				w["solo_di"] = squadra_compito
			elif not w.id in SQUADRA:
				w["chi"] = i
	var res := {}
	var costi := {}
	for j in att:
		costi[j] = _percorsi(r, j).c
	var liberi := lav.duplicate()
	if opz.get("lav", 1) == 0:
		liberi = liberi.filter(func(w): return w.id in SQUADRA)
	# chi ha già un lavoro lo tiene (niente staffette: un solo esploratore alla volta)
	if opz.get("stabile", 1) == 1:
		var tenuti := []
		for w in liberi:
			var tipo: String = w.id.substr(0, 7) if w.id.begins_with("esplora") else w.id
			var j: int = incarichi.get(tipo, -1)
			if j >= 0 and j in att and not res.has(j) and costi[j].get(w.stanza, 99.0) < 60.0 and (not w.has("chi") or w.chi == j) and (not w.has("solo_di") or j in w.solo_di):
				res[j] = w
				tenuti.append(w)
		for w in tenuti:
			liberi.erase(w)
	var n_lav0 := 0
	for j in res:
		if not res[j].id in SQUADRA:
			n_lav0 += 1
	if n_lav0 >= _max_lav(r):
		liberi = liberi.filter(func(w): return w.id in SQUADRA)
	while not liberi.is_empty() and res.size() < att.size():
		var bj := -1
		var bl := -1
		var bv := 1e9
		for li in liberi.size():
			var w: Dictionary = liberi[li]
			for j in att:
				if res.has(j) or (w.has("chi") and w.chi != j) or (w.has("solo_di") and not j in w.solo_di):
					continue
				var v: float = costi[j].get(w.stanza, 99.0) - 3.0 * w.prio
				if not w.has("corr") and r.stanze.has(w.stanza) and r.stanze[w.stanza].guasto and not _puo_riparare(r, j):
					v += 40.0
				if w.has("max") and costi[j].get(w.stanza, 99.0) > w.max:
					v += 100.0
				# chi è malmesso non va lontano
				var q: Dictionary = r.pg[j]
				if r.stato_salute(q) == "pesante" or q.ferite.size() >= 2:
					v += 12.0
				if v < bv:
					bv = v
					bj = j
					bl = li
		if bj < 0 or bv > 60.0:
			break
		res[bj] = liberi[bl]
		var wid: String = liberi[bl].id
		incarichi[wid.substr(0, 7) if wid.begins_with("esplora") else wid] = bj
		liberi.remove_at(bl)
		# lavori dei compiti: al massimo N personaggi alla volta lontano dal rifugio
		var max_lav: int = _max_lav(r)
		var n_lav := 0
		for j in res:
			if not res[j].id in SQUADRA:
				n_lav += 1
		if n_lav >= max_lav:
			liberi = liberi.filter(func(w): return w.id in SQUADRA)
	return res

func _max_lav(r) -> int:
	if r.modo == "coop":
		return opz.get("lav", 1)
	return opz.get("lav_semi", 2)

## via di fuga per i: {"stanza", "uso", "attendi"} o vuoto
func _fuga(r, i: int) -> Dictionary:
	var p: Dictionary = r.pg[i]
	var conds := _condizioni(r, i)
	var serve_lander: bool = p.dati and ("dati_lander" in conds)
	var porta_uovo: bool = p.uova > 0 and conds.any(func(c): return c in ["uovo_fuori", "uova_fuori2", "uovo"])
	var porta_dati: bool = p.dati and conds.any(func(c): return c in ["dati_fuori", "dati_lander"])
	var d: Dictionary = _percorsi(r, i)
	var opz := []
	var nav := _stanza_def(r, "escape_shuttle")
	if nav != "" and not r.stanze[nav].guasto and not serve_lander:
		opz.append({"stanza": nav, "uso": "", "c": d.c.get(nav, 99.0)})
	var esplode: bool = r.auto_round >= 0
	if r.hib_attivo and r.hib_scoperto and not esplode and not porta_uovo and not porta_dati:
		opz.append({"stanza": Mappa.IBERNATORIO, "uso": "", "c": d.c.get(Mappa.IBERNATORIO, 99.0) + 1.0})
	if r.lander == "atterrato":
		opz.append({"stanza": r.lander_stanza, "uso": "sali", "c": d.c.get(r.lander_stanza, 99.0) - 1.0})
	elif r.lander == "volo" and _lander_possibile(r):
		var att: bool = not _lander_sicuro(r)
		var dove: String = r.lander_stanza
		if r.stanze[dove].fuoco:
			# si aspetta in una stanza vicina senza Incendio
			var bv := 1e9
			for k in r.corridoi_di(dove):
				var o: String = r.altro_capo(k, dove)
				if not r.stanze.has(o) or r.stanze[o].fuoco or r.porta_chiusa(k):
					continue
				var v: float = d.c.get(o, 99.0) + 3.0 * r.intrusi_in(o).size()
				if v < bv:
					bv = v
					dove = o
		opz.append({"stanza": dove, "uso": "sali", "attendi": true, "c": d.c.get(dove, 99.0) + (8.0 if att else 2.0)})
	var best := {}
	for o in opz:
		if o.c >= 90.0:
			continue   # irraggiungibile per ora
		if best.is_empty() or o.c < best.c:
			best = o
	return best

## è il momento di fuggire (o di andare ad aspettare il Lander)?
func _ora_di_fuggire(r, i: int, lavoro: Dictionary, f: Dictionary) -> bool:
	var p: Dictionary = r.pg[i]
	if f.is_empty():
		return false
	var mancano: int = 14 - r.round
	if r.auto_round >= 0:
		mancano = mini(mancano, r.auto_round - r.round - 1)
	var passi: int = int(f.c / 1.5) + 1
	if mancano <= 1 + passi / 2:
		return true
	if r.stato_salute(p) == "pesante" or p.ferite.size() >= 2 or p.larva:
		return true
	if lavoro.is_empty():
		return true
	return false

# ---------------------------------------------------------------------
#  Squadra compatta: i compagni in forze avanzano INSIEME, una stanza per volta,
#  verso una sola meta (il lavoro più importante fra quelli di tutti). Chi apre
#  la strada aspetta gli altri; nessuno attraversa un Corridoio pieno di Intrusi.
# ---------------------------------------------------------------------
func _membri_squadra(r) -> Array:
	var l := []
	for q in r.pg:
		if q.stato != "attivo" or not q.ia or _imp(q.i) != 1:
			continue
		if r.stato_salute(q) == "pesante" or q.ferite.size() >= 2 or q.larva:
			continue
		l.append(q.i)
	return l

func _meta_squadra(r, membri: Array) -> Dictionary:
	var cand := []
	for j in membri:
		for w in _lavori(r, j):
			var x: Dictionary = w.duplicate()
			x["di"] = j
			cand.append(x)
	if cand.is_empty():
		return {}
	var cur: Dictionary = incarichi.get("meta_sq", {})
	if not cur.is_empty():
		for x in cand:
			if x.id == cur.id and x.di == cur.di and x.stanza == cur.stanza and x.get("corr", "") == cur.get("corr", ""):
				return x
	var best := {}
	var bv := -1e9
	for x in cand:
		var c: float = _costo_verso(r, x.di, x.stanza)
		if c > float(opz.get("sq_max", 14)):
			continue
		var v: float = 10.0 * x.get("prio", 0) - c - 0.01 * x.di
		if x.get("compito", false):
			v += 5.0
		if v > bv:
			bv = v
			best = x
	if not best.is_empty():
		incarichi["meta_sq"] = {"id": best.id, "di": best.di, "stanza": best.stanza, "corr": best.get("corr", "")}
	return best

func _squadra(r, i: int) -> Dictionary:
	var membri := _membri_squadra(r)
	if not i in membri or membri.size() < 2:
		return {}
	var meta := _meta_squadra(r, membri)
	if meta.is_empty():
		return {}
	var T: String = meta.stanza
	var fronte := -1
	var cf := 1e9
	for j in membri:
		var c: float = _costo_verso(r, j, T)
		if c < cf - 0.01:
			cf = c
			fronte = j
	var F: String = r.pg[fronte].pos
	var qui: String = r.pg[i].pos
	var fermo := {"stanza": qui, "attendi": true, "c": 0.0, "motivo": "aspetta_scorta", "squadra": true, "lavoro": meta}
	if qui != F:
		# raggiungere chi è in testa, ma mai attraverso un Corridoio con Intrusi
		var k := _corr_verso(r, i, F)
		if k == "" or not r.intrusi_corr(k).is_empty():
			return fermo
		return {"stanza": F, "c": _costo_verso(r, i, F), "motivo": "raggiungi", "squadra": true, "lavoro": meta}
	var tutti := true
	var passato := false
	for j in membri:
		if r.pg[j].pos != F and _costo_verso(r, j, F) < 7.0:
			tutti = false
		if r.pg[j].passato and r.pg[j].pos == F:
			passato = true
	if F == T and not meta.has("corr"):
		# alla stanza del lavoro: lo fa chi deve, gli altri coprono
		var squadra_lav: bool = meta.id in SQUADRA or meta.get("compito", false)
		if i == meta.di or (squadra_lav and r.pg[meta.di].pos != T and i == fronte):
			var x: Dictionary = meta.duplicate()
			x["motivo"] = meta.id
			x["squadra"] = true
			x["lavoro"] = meta
			return x
		return fermo
	if not tutti or passato:
		return fermo
	var x2: Dictionary = meta.duplicate()
	x2["motivo"] = meta.id
	x2["squadra"] = true
	x2["lavoro"] = meta
	if F == T:
		return x2   # esplorare attraverso meta.corr
	x2.erase("corr")
	x2.erase("uso")
	var k2 := _corr_verso(r, i, T)
	if k2 == "" or not r.intrusi_corr(k2).is_empty():
		return fermo
	return x2

## piano strategico di i: {"stanza", "uso", "corr", "attendi", "motivo"}
func _strategia(r, i: int) -> Dictionary:
	if opz.get("campo", 0) == 1 and r.lander in ["volo", "atterrato"]:
		return {"stanza": r.lander_stanza, "uso": "sali", "attendi": true, "c": _costo_verso(r, i, r.lander_stanza), "motivo": "fuga"}
	if opz.get("compatta", 0) == 1 and _imp(i) == 1:
		var sq := _squadra(r, i)
		if not sq.is_empty():
			var f0 := _fuga(r, i)
			if _ora_di_fuggire(r, i, sq.lavoro, f0):
				var xf := f0.duplicate()
				xf.motivo = "fuga"
				return xf
			return sq
	var ass := _assegna(r, i)
	var lavoro: Dictionary = ass.get(i, {})
	var f := _fuga(r, i)
	if lavoro.is_empty() and opz.get("aa", 0) == 2 and r.modo == "coop":
		for j in ass:
			if ass[j].id == "esploraB_aa" and r.pg[j].stato == "attivo":
				var x := {"stanza": r.pg[j].pos, "attendi": true, "motivo": "scorta"}
				if r.pg[j].pos == r.pg[i].pos:
					x["c"] = 0.0
				return x
	# esplorazione di gruppo: chi non ha un lavoro scorta un compagno che esplora
	if lavoro.is_empty() and opz.get("gruppo", 0) >= 1:
		var p0: Dictionary = r.pg[i]
		var sano: bool = r.stato_salute(p0) == "sano" and p0.ferite.size() < 2 and not p0.larva and r.carte_pagabili(p0).size() >= opz.get("gruppo_carte", 2)
		var mancano0: int = 14 - r.round
		if sano and mancano0 > 3:
			var bj := -1
			var bd := 99.0
			for j in ass:
				if j == i or r.pg[j].stato != "attivo":
					continue
				var idj: String = ass[j].id
				if not (idj.begins_with("esplora") or idj.begins_with("giro") or ass[j].get("compito", false) or (_imp(i) == 1 and not idj in ["lsvA", "aa", "spegni", "hib"])):
					continue
				if r.modo != "coop" and not ass[j].get("compito", false) and opz.get("gruppo", 0) == 1 and not idj in SQUADRA and _imp(i) == 0:
					continue   # in semicooperativa si scorta solo per il compito o per i lavori di squadra
				var dj: float = _costo_verso(r, i, r.pg[j].pos)
				if dj < bd:
					bd = dj
					bj = j
			if bj >= 0 and bd < opz.get("gruppo_dist", 6):
				var dc: String = r.pg[bj].pos
				if dc == r.pg[i].pos:
					return {"stanza": dc, "attendi": true, "c": 0.0, "motivo": "scorta"}
				return {"stanza": dc, "c": bd, "motivo": "scorta"}
	if _ora_di_fuggire(r, i, lavoro, f):
		var x := f.duplicate()
		x.motivo = "fuga"
		return x
	if not lavoro.is_empty():
		var x := lavoro.duplicate()
		x.motivo = lavoro.id
		# avanzare insieme: prima di lasciare la stanza si aspetta un compagno libero che faccia da scorta
		if opz.get("insieme", 0) == 1 and _imp(i) == 1 and x.get("stanza", "") != r.pg[i].pos and not lavoro.id in ["lsvA", "aa", "spegni", "hib"]:
			var chiave_a := "%d:%d" % [i, r.round]
			if attese.get(chiave_a, 0) < opz.get("attese", 1) and r.intrusi_in(r.pg[i].pos).is_empty():
				var qui := false
				var vicino := false
				for q in r.pg:
					if q.i == i or q.stato != "attivo" or not q.ia or ass.has(q.i):
						continue
					if r.stato_salute(q) != "sano" or q.larva:
						continue
					if q.pos == r.pg[i].pos:
						qui = true
					elif _costo_verso(r, q.i, r.pg[i].pos) < 6.0:
						vicino = true
				if vicino and not qui:
					attese[chiave_a] = attese.get(chiave_a, 0) + 1
					return {"stanza": r.pg[i].pos, "attendi": true, "c": 0.0, "motivo": "aspetta_scorta"}
		return x
	# niente da fare e nessuna via di fuga: esplorare verso la Sezione C (Navetta, Ibernatorio)
	if not _lander_possibile(r) and opz.get("abbattuto", 0) == 2:
		# un esploratore cerca la Navetta o il Controllo C, gli altri tengono il fortino
		var capo2: int = incarichi.get("esploratore", -1)
		if capo2 < 0 or r.pg[capo2].stato != "attivo":
			capo2 = -1
			for q in r.pg:
				if q.stato == "attivo" and q.ia and (capo2 < 0 or _forza(r, q) > _forza(r, r.pg[capo2])):
					capo2 = q.i
			incarichi["esploratore"] = capo2
		if capo2 >= 0 and capo2 != i and r.stanze.has(Mappa.ATTERRAGGIO):
			return {"stanza": Mappa.ATTERRAGGIO, "attendi": true, "motivo": "fortino"}
	if not _lander_possibile(r) and opz.get("abbattuto", 0) == 1:
		# si esplora in gruppo: il capofila apre la strada, gli altri lo seguono
		var capo := -1
		for q in r.pg:
			if q.stato == "attivo" and q.ia and (capo < 0 or r.stato_salute(q) == "sano" and r.stato_salute(r.pg[capo]) != "sano"):
				capo = q.i
		if capo >= 0 and capo != i:
			var dc: String = r.pg[capo].pos
			if dc != r.pg[i].pos:
				return {"stanza": dc, "motivo": "segue"}
			return {"stanza": dc, "attendi": true, "motivo": "segue"}
	var e := _esplorazione_sez(r, i, "C")
	if not e.is_empty() and r.round <= opz.get("esp_max", 11) and not _lander_possibile(r):
		return {"stanza": e.stanza, "corr": e.corr, "motivo": "esplora"}
	return {}

## nessun lavoro per compito/obiettivo ancora possibile per i (o per la squadra in coop)
func _niente_da_fare(r, i: int) -> bool:
	if r.modo == "coop":
		return _compiti_fatti(r)
	var conds := _condizioni(r, i)
	if conds.is_empty():
		return true
	return _lavori(r, i).filter(func(w): return not w.id in SQUADRA).is_empty()

## il Lander decolla adesso? (aspetta solo un compagno già nella Zona d'atterraggio, se è tranquilla)
func _compiti_fatti(r) -> bool:
	return r.compiti.all(func(c): return r.condizione_compito(c))

func _decolla(r, i: int) -> bool:
	# cooperativa: partire coi Compiti incompiuti vuol dire perdere; si aspetta finché c'è tempo
	if r.modo == "coop" and opz.get("coop_attesa", 1) == 1 and not _compiti_fatti(r) and r.round < 12 and r.auto_round < 0:
		return false
	if r.round >= 13 or opz.get("aspetta", 1 if r.modo == "coop" else 0) == 0:
		return true
	if r.auto_round >= 0 and r.auto_round - r.round <= 1:
		return true
	if not r.intrusi_in(r.lander_stanza).is_empty():
		return true
	var vicini_corr := 0
	for k in r.corridoi_di(r.lander_stanza):
		vicini_corr += r.intrusi_corr(k).size()
	if vicini_corr >= 3:
		return true
	for q in r.pg:
		if q.i == i or q.stato != "attivo":
			continue
		if q.pos == r.lander_stanza and r.stato_salute(q) != "pesante":
			return false
	return true

# =====================================================================
#  Pianificazione: prova le azioni possibili su copie della partita,
#  gioca il resto del turno, del round e del round successivo, e valuta il risultato
# =====================================================================

## riparare: la stanza (Zona d'atterraggio) o la propria arma guasta; scelta pronta o {}
func _ripara(r, i: int, ok: Dictionary, carte: int, cosa: String) -> Dictionary:
	var p: Dictionary = r.pg[i]
	var cr = _carta(r, i, ["fast_repairs"])
	if cr < 0 and carte >= 2:
		cr = _carta(r, i, ["repairs"])
	if cr >= 0:
		piano[i] = {"guasto": true, "ripara": cosa}
		return {"tipo": "carta", "carta": cr}
	for o in r.tutti_oggetti(p):
		if o.id in ["tools", "duct_tape"] and ok.has("oggetto") and r.oggetto_usabile(i, o):
			piano[i] = {"ogg": o.nome, "guasto": true, "ripara": cosa}
			return {"id": "oggetto"}
	return {}

func _arma_da_riparare(r, p: Dictionary) -> String:
	var tutti: Array = r.tutti_oggetti(p)
	var funzionante := false
	var rotta := ""
	for a in r.armi(p):
		if not "distanza" in a.tratti:
			continue
		if a.guasto:
			if rotta == "":
				rotta = "o" + str(tutti.find(a))
		else:
			funzionante = true
	return "" if funzionante else rotta

func def_no_sic(r, s: String) -> bool:
	return r.def_stanza(r.stanze[s].def).get("no_sicurezza", false)

func _forza(r, q: Dictionary) -> float:
	var v: float = 10.0 - q.ferite.size() * 2.0 + (2.0 if r.stato_salute(q) == "sano" else (0.0 if r.stato_salute(q) == "ferito" else -3.0))
	return v + 0.3 * q.oss

func _scorte_lz(r) -> bool:
	return r.lz_scorte.values().any(func(n): return n > 0)

func _azioni_round(r, i: int) -> int:
	var tg: Array = turni.get(i, [-1, 0])
	return tg[1] if tg[0] == r.round else 0

func _conta_azione(r, i: int, scelta) -> void:
	if scelta is Dictionary and scelta.get("id", "") == "passa":
		return
	var tg: Array = turni.get(i, [-1, 0])
	if tg[0] != r.round:
		tg = [r.round, 0]
	tg[1] += 1
	turni[i] = tg

func vieta(i: int, scelta) -> void:
	if not vietate.has(i):
		vietate[i] = []
	vietate[i].append(JSON.stringify(scelta))

func _vietata(i: int, scelta) -> bool:
	return vietate.has(i) and JSON.stringify(scelta) in vietate[i]

func scegli_azione(r, i: int, op: Array):
	var sc = await _scegli_azione(r, i, op)
	_conta_azione(r, i, sc)
	return sc

func _scegli_azione(r, i: int, op: Array):
	var h = scegli_euristica(r, i, op)
	if _vietata(i, h):
		h = {"id": "passa"}
	if not pianifica or prova_carte or not (h is Dictionary) or h.get("tipo", "") == "obiettivo":
		return h
	if not r.has_method("clona") or r.pg[i].stato != "attivo":
		return h
	var cands: Array = _candidati(r, i, op, h)
	var modo0: int = _imp(i)
	cands[0]["modo"] = modo0
	if opz.get("cambia_modo", 1) == 1 and r.modo != "coop":
		# la stessa situazione giocata nell'altro modo (prudente invece che ambizioso, o viceversa)
		var piano0: Dictionary = piano.get(i, {}).duplicate(true)
		var salva := [incarichi.duplicate(), esplorate.duplicate(), attese.duplicate(), ritorno.duplicate(true), cercate.duplicate(true), ultimo_ritardo]
		modi[i] = 1 - modo0
		var h2 = scegli_euristica(r, i, op)
		var piano2: Dictionary = piano.get(i, {}).duplicate(true)
		if modi.has(i) and opz.get("impegno", 1) == modo0:
			modi.erase(i)
		else:
			modi[i] = modo0
		piano[i] = piano0
		incarichi = salva[0]
		esplorate = salva[1]
		attese = salva[2]
		ritorno = salva[3]
		cercate = salva[4]
		ultimo_ritardo = salva[5]
		_cp.clear()
		if h2 is Dictionary and h2.get("tipo", "") != "obiettivo" and not _vietata(i, h2):
			cands.insert(1, {"scelta": h2, "piano": piano2, "k": "modo%d" % (1 - modo0), "modo": 1 - modo0})
	if cands.size() <= 1:
		return h
	statistiche.decisioni += 1
	var t0 := Time.get_ticks_msec()
	# quanto lontano guardare: due round dopo quello in corso se il dispositivo è abbastanza veloce, altrimenti uno
	_oriz = opz.get("orizzonte", 0)
	if _oriz <= 0:
		_oriz = 2 if budget_ms / maxf(_ms_sim, 0.5) >= 90.0 else 1
	var sim0: int = statistiche.simulazioni
	# confronto a coppie con gli stessi semi (stessa fortuna) contro la scelta euristica.
	# Primo giro: tutte le alternative con un seme; poi restano in gara l'euristica, l'altro modo
	# e le alternative più promettenti, così ognuna riceve abbastanza prove.
	var valori := {}     # k -> Array di valori, uno per seme
	var vivi: Array = cands.duplicate()
	var base: int = randi() % 1000000
	var giro := 0
	var tieni: int = opz.get("tieni", 3)
	while true:
		var seme: int = base + giro * 7919
		for c in vivi.duplicate():
			if not vivi.has(c):
				continue
			var v: float = await _simula(r, i, c, seme)
			if not valori.has(c.k):
				valori[c.k] = []
			valori[c.k].append(v)
			statistiche.simulazioni += 1
			if giro == 0 and c == cands[0]:
				# dispositivo lento (poche simulazioni nel tempo a disposizione): meno alternative, ma provate bene
				var una: float = maxf(1.0, float(Time.get_ticks_msec() - t0))
				var possibili: int = int(budget_ms / una)
				var n_altri: int = clampi(possibili / 5 - 2, 1, 9)
				var altri0: Array = vivi.filter(func(x): return not (x == cands[0] or x.has("modo")))
				if altri0.size() > n_altri:
					vivi = vivi.filter(func(x): return x == cands[0] or x.has("modo")) + altri0.slice(0, n_altri)
				tieni = mini(tieni, n_altri)
		giro += 1
		var t: int = Time.get_ticks_msec() - t0
		if t > budget_ms or giro >= simulazioni * 8:
			break
		if not r.veloce and Engine.get_main_loop() != null:
			await Engine.get_main_loop().process_frame   # l'interfaccia resta fluida mentre l'IA pensa
		if giro == 1 and vivi.size() > tieni + 2:
			var fissi: Array = vivi.filter(func(c): return c == cands[0] or c.has("modo"))
			var altri: Array = vivi.filter(func(c): return not (c == cands[0] or c.has("modo")))
			altri.sort_custom(func(a, b): return valori[a.k][0] > valori[b.k][0])
			vivi = fissi + altri.slice(0, tieni)
	var fatte: int = statistiche.simulazioni - sim0
	if fatte > 0:
		# tempo medio di una simulazione a orizzonte 1 (media mobile)
		var ms: float = float(Time.get_ticks_msec() - t0) / fatte / (1.5 if _oriz >= 2 else 1.0)
		_ms_sim = ms if _ms_sim <= 0.0 else lerpf(_ms_sim, ms, 0.2)
	var best = cands[0]
	var bv := 0.0
	for c in cands.slice(1):
		if not valori.has(c.k):
			continue
		var d: Vector2 = _diff(valori, c.k, cands[0].k)
		var n: int = mini(valori[c.k].size(), valori[cands[0].k].size())
		if n < (3 if c.has("modo") else 4):
			continue
		# miglioramento medio meno 2 errori standard, oltre una soglia minima;
		# fra i due modi (ambizioso / prudente) basta un vantaggio più piccolo: sono entrambi piani sensati
		var prudente: float = d.x - 2.0 * d.y - 60.0
		if c.has("modo") and c.modo != modo0:
			prudente = d.x - float(opz.get("modo_se", 10)) / 10.0 * d.y - float(opz.get("modo_soglia", 20))
		if prudente > bv:
			bv = prudente
			best = c
	if best != cands[0]:
		statistiche.cambi += 1
		if opz.get("debug", 0) >= 1:
			var dd: Vector2 = _diff(valori, best.k, cands[0].k)
			print("      [PIANO] %s R%d: %s%s -> %s%s  (+%.0f ±%.0f, n=%d)" % [r.pg[i].nome, r.round, cands[0].scelta, cands[0].piano, best.scelta, best.piano, dd.x, dd.y, valori[best.k].size()])
	piano[i] = best.piano.duplicate(true)
	if best.has("modo") and best.modo != modo0:
		modi[i] = best.modo
		statistiche["modi"] = statistiche.get("modi", 0) + 1
	return best.scelta

## differenza media (x) e suo errore standard (y) fra i valori di a e b sugli stessi semi
func _diff(valori: Dictionary, a: String, b: String) -> Vector2:
	var va: Array = valori.get(a, [])
	var vb: Array = valori.get(b, [])
	var n: int = mini(va.size(), vb.size())
	if n == 0:
		return Vector2(-1e9, 0)
	var m := 0.0
	for k in n:
		m += va[k] - vb[k]
	m /= n
	var q := 0.0
	for k in n:
		q += pow(va[k] - vb[k] - m, 2)
	var se: float = sqrt(q / maxi(1, n - 1) / n) if n > 1 else 1e6
	return Vector2(m, se)

func _candidati(r, i: int, op: Array, h) -> Array:
	var p: Dictionary = r.pg[i]
	var l: Array = []
	var visti := {}
	var agg := func(scelta: Dictionary, pi: Dictionary):
		var k := JSON.stringify(scelta) + JSON.stringify(pi)
		if visti.has(k) or _vietata(i, scelta):
			return
		visti[k] = true
		l.append({"scelta": scelta, "piano": pi, "k": k})
	agg.call(h, piano.get(i, {}).duplicate(true))
	agg.call({"id": "passa"}, {})
	for a in op:
		if not a.ok:
			continue
		match a.id:
			"passa":
				pass
			"muovi", "cauto":
				for k in r.corridoi_di(p.pos):
					if r.puo_attraversare(i, k):
						agg.call({"id": a.id}, {"corr": k})
			"raffica":
				for k in r.corridoi_di(p.pos):
					if not r.porta_chiusa(k) and not r.intrusi_corr(k).is_empty():
						agg.call({"id": "raffica"}, {"raffica": k})
			"scambio":
				pass
			"stanza":
				agg.call({"id": "stanza"}, {})
				var d: String = r.stanze[p.pos].def
				if d.begins_with("lsc"):
					agg.call({"id": "stanza"}, {"stanza": "lsv"})
					if d == "lsc_c":
						agg.call({"id": "stanza"}, {"stanza": "hib"})
			_:
				agg.call({"id": a.id}, {})
	for j in p.mano.size():
		if p.mano[j].k == "azione" and r.carta_giocabile(i, p.mano[j]):
			agg.call({"tipo": "carta", "carta": j}, {})
	return l.slice(0, 10)

func _simula(r, i: int, c: Dictionary, seme := -1) -> float:
	var g2 = r.clona(seme)
	g2.set_meta("clone", true)
	var ia2 = get_script().new()
	ia2.pianifica = false
	ia2.piano = piano.duplicate(true)
	ia2.piano[i] = c.piano.duplicate(true)
	ia2.cercate = cercate.duplicate()
	ia2.esplorate = esplorate.duplicate()
	ia2.opz = opz
	ia2.vietate = vietate.duplicate(true)
	ia2.turni = turni.duplicate(true)
	ia2.incarichi = incarichi.duplicate()
	ia2.solo_fuga = solo_fuga
	ia2.modi = modi.duplicate()
	if c.has("modo"):
		ia2.modi[i] = c.modo
	ia2.attese = attese.duplicate()
	ia2.ritorno = ritorno.duplicate(true)
	g2.ia = ia2
	var fatta: bool = await g2.esegui(i, c.scelta)
	await g2.simula_orizzonte(i, fatta, _oriz)
	var v := valuta(g2, i)
	g2.eff = null   # rompe il riferimento circolare: la copia viene liberata
	g2.ia = null
	return v

## valore della situazione per il personaggio i (e, in parte, per la squadra)
var _vt := false

func valuta(r, i: int) -> float:
	_cp.clear()
	var v := 0.0
	var coop: bool = r.modo == "coop"
	# «giocare per vincere»: fuggire senza l'obiettivo è una sconfitta come morire,
	# quindi contano di più missione e obiettivi e un po' meno la pelle
	var vt: bool = opz.get("vittoria", 0) == 1
	_vt = vt
	for q in r.pg:
		var w: float = 1.0 if q.i == i else (0.85 if coop else 0.3)
		v += w * _valore_pg(r, q)
	# compiti e obiettivi (solo quelli che contano per i)
	var p: Dictionary = r.pg[i]
	for c in r.compiti:
		var fatti = 0
		for x in c.get("cond", []):
			if r.cond(x):
				fatti += 1
		v += (float(opz.get("v_cond", 450)) if vt else 120.0) * fatti
		if r.condizione_compito(c):
			v += float(opz.get("v_compito", 1200)) if vt else 350.0
	if not coop and p.stato != "morto" and not p.obiettivi.is_empty():
		var vivi = r.pg.filter(func(q): return q.stato != "morto").map(func(q): return q.i)
		var obs: Array = [p.obiettivi[p.scelto]] if p.scelto >= 0 else p.obiettivi
		if obs.any(func(o): return r.condizione_obiettivo(i, o, vivi)):
			v += float(opz.get("v_ob", 900)) if vt else 300.0
	# avanzamento del piano strategico (distanza dalla meta di ciascuno)
	for q in r.pg:
		if q.stato != "attivo" or not (coop or q.i == i):
			continue
		var w2: float = 1.0 if q.i == i else 0.7
		var st := _strategia(r, q.i)
		if not st.is_empty():
			var cst: float = _costo_verso(r, q.i, st.stanza) + (2.0 if st.has("corr") else 0.0)
			v -= w2 * (float(opz.get("v_passo", 40)) if vt else 25.0) * minf(cst, 20.0)
		if q.dati:
			v += 60.0
		if q.uova > 0:
			v += 60.0
	# vie di fuga disponibili
	if _lander_sicuro(r):
		v += 200.0
	elif r.lander == "distrutto":
		v -= 150.0
	if r.hib_attivo and r.auto_round < 0:
		v += 120.0
	if r.aa_visto:
		v += 40.0
	# pressione degli Intrusi sulla mappa
	v -= 6.0 * r.intrusi.filter(func(x): return x.get("tipo", "") not in ["X", "Y"]).size()
	if r.finita_partita and not r.esito.is_empty():
		if i in r.esito.get("vincitori", []):
			v += float(opz.get("v_vince", 3500)) if vt else 1500.0
	return v

func _valore_pg(r, q: Dictionary) -> float:
	if _vt:
		match q.stato:
			"morto":
				return -float(opz.get("v_morte", 1400))
			"fuggito":
				return float(opz.get("v_fuga", 900)) + (100.0 if q.fuga == "lander" else 0.0)
			"ibernato":
				return float(opz.get("v_fuga", 900)) - 100.0
			"lander":
				return float(opz.get("v_fuga", 900)) - 200.0
	match q.stato:
		"morto":
			return -3000.0
		"fuggito":
			return 2600.0 + (300.0 if q.fuga == "lander" else 0.0)
		"ibernato":
			return 2200.0
		"lander":
			return 2000.0
	var v := 0.0
	v -= 55.0 * q.salute
	v -= 140.0 * q.ferite.size()
	if r.stato_salute(q) == "pesante":
		v -= 250.0
	if q.larva:
		v -= 300.0
	v -= 20.0 * (q.mano.filter(func(c): return c.k == "contam").size() + q.mazzo.filter(func(c): return c.k == "contam").size() + q.scarti.filter(func(c): return c.k == "contam").size())
	if q.oss <= 3:
		v -= 90.0 * (4 - q.oss)
	if q.soffoca:
		v -= 500.0
	v += 4.0 * q.oss
	var s: String = q.pos
	if r.stanze.has(s):
		var nem = r.intrusi_in(s).filter(func(x): return x.get("tipo", "") not in ["X", "Y"])
		for x in nem:
			v -= {"larva": 70.0, "adulto": 160.0, "drone": 200.0, "regina": 420.0}.get(x.t, 150.0)
		if r.stanze[s].fuoco:
			v -= 120.0
		v += 25.0 * mini(r.stanze[s].sic, 2)
		if not r.supporto_attivo(Mappa.sezione(s)) and q.oss <= 4:
			v -= 40.0
		for k in r.corridoi_di(s):
			if r.porta_chiusa(k):
				continue
			v -= 22.0 * r.intrusi_corr(k).size()
			if r.corridoi[k].seg:
				v -= 6.0
	# munizioni, ossigeno e medikit di scorta
	v += 12.0 * r.conta_gettoni(q, "O") + 10.0 * r.conta_gettoni(q, "K") + 8.0 * r.conta_gettoni(q, "M")
	for a in r.armi(q):
		if r.arma_a_distanza_pronta(q, a):
			v += 30.0
	# a fine partita conta essere vicini a una via di fuga
	var tardi: bool = r.round >= 8 or (r.lander == "atterrato") or (r.auto_round >= 0 and r.auto_round - r.round <= 3)
	if tardi:
		var f := _fuga(r, q.i)
		if not f.is_empty():
			v -= 25.0 * minf(f.c, 12.0)
		else:
			v -= 150.0
	return v

# =====================================================================
#  Scelta dell'azione (euristica: usata da sola nelle simulazioni)
# =====================================================================

func scegli_euristica(r, i: int, op: Array):
	var az = _scegli_eur(r, i, op)
	if OS.has_environment("DIAG_RAF"):
		var p0: Dictionary = r.pg[i]
		var n0 := 0
		for k in r.corridoi_di(p0.pos):
			if not r.porta_chiusa(k):
				n0 = maxi(n0, r.intrusi_corr(k).size())
		if n0 > 0:
			var puo: bool = op.any(func(a): return a.id == "raffica" and a.ok)
			print("DIAGR adj=%d comb=%s puo=%s mun=%d carte=%d -> %s" % [n0, str(r.in_combattimento(i)), str(puo), _munizioni(r, p0), r.carte_pagabili(p0).size(), str(az.get("id", az.get("tipo", "?"))) if az is Dictionary else "?"])
	return az

## Sangrevores: liberarsi delle Infezioni (a fine partita uccidono) e usare il Sangue contaminato
func _sangrevori(r, i: int, ok: Dictionary, carte: int) -> Dictionary:
	var p: Dictionary = r.pg[i]
	var soli: bool = r.altri_qui(i).is_empty()
	var intr: int = r.intrusi_in(p.pos).size()
	if opz.get("inf_gioca", 1) == 1:
		for j in p.mano.size():
			var c: Dictionary = p.mano[j]
			if not c.get("inf", false) or not r.carta_giocabile(i, c) or _vietata(i, {"tipo": "carta", "carta": j}):
				continue
			var gioca := false
			match c.id:
				"from_darkness":
					gioca = r.pg.any(func(q): return q.i != i and q.stato == "attivo" and Mappa.sezione(q.pos) == Mappa.sezione(p.pos)) or intr == 0
				"blood_sacrifice":
					gioca = r.modo != "coop" and p.salute < 4
				"forced_ceasefire":
					gioca = r.modo != "coop" and _munizioni(r, p) >= 3
				"breathless":
					gioca = r.modo != "coop" and p.oss >= 4
				"gift_king", "terrifying_audience", "unavoidable_fear":
					gioca = r.modo != "coop" and (not soli or c.id == "gift_king") and r.pg.any(func(q): return q.i != i and q.stato == "attivo")
				"bloodlust":
					gioca = (r.modo != "coop" and not soli) or p.salute < 3
				"hypnotic_rule":
					gioca = r.modo != "coop" and carte <= 1
			if gioca:
				return {"tipo": "carta", "carta": j}
	if ok.has("sang_usa") and opz.get("sangue", 1) == 1:
		var usa := false
		match str(p.sangue[0].id):
			"regeneration":
				usa = p.salute >= 2
			"superior_performance":
				usa = carte <= 3 and intr == 0
			"red_eyes":
				usa = intr > 0 and (soli or r.modo != "coop")
			"deepening_stain":
				usa = false
			"brotherhood":
				usa = r.modo != "coop" and (p.salute >= 2 or not p.ferite.is_empty())
			"only_servant":
				usa = r.corridoi_di(p.pos).any(func(k): return r.ghoul_nel(k) > 0) and not r.regina_viva
			"crowd_control":
				usa = r.conta_modelli("adulto") >= 2
		if usa:
			return {"id": "sang_usa"}
	return {}

func _scegli_eur(r, i: int, op: Array):
	var p: Dictionary = r.pg[i]
	_cp.clear()
	_r = r
	_i = i
	piano[i] = {}
	var ok = {}
	for a in op:
		if a.ok and not _vietata(i, {"id": a.id}):
			ok[a.id] = a.costo
	var carte: int = r.carte_pagabili(p).size()
	# obiettivo: lo sceglie al primo turno
	# obiettivo: si sceglie solo quando uno dei due è già raggiunto (pesca carte in più);
	# altrimenti a fine partita si tiene automaticamente quello riuscito
	if r.modo != "coop" and p.scelto < 0 and p.obiettivi.size() == 2 and not _vietata(i, {"tipo": "obiettivo", "k": 0}) and not _vietata(i, {"tipo": "obiettivo", "k": 1}):
		var vivi_ora: Array = r.pg.filter(func(q): return q.stato != "morto").map(func(q): return q.i)
		for k in 2:
			var cnd: String = p.obiettivi[k].cond
			if cnd in ["unico", "no_compito", "nessuno_lander"] or cnd.begins_with("giocatore") or cnd == "preferiti":
				continue   # dipendono da chi sopravvive: si decide alla fine
			if r.condizione_obiettivo(i, p.obiettivi[k], vivi_ora):
				return {"tipo": "obiettivo", "k": k}
	# come fanno i giocatori veri: scartare presto un Obiettivo vale carte in più (3, poi 2, poi 1)
	if r.modo != "coop" and p.scelto < 0 and p.obiettivi.size() == 2 and r.round <= opz.get("ob_presto", 0) and not _vietata(i, {"tipo": "obiettivo", "k": 0}) and not _vietata(i, {"tipo": "obiettivo", "k": 1}):
		var mira := _obiettivo_mira(r, i)
		var km: int = p.obiettivi.find(mira)
		if km >= 0:
			return {"tipo": "obiettivo", "k": km}
	if r.sang():
		var sg := _sangrevori(r, i, ok, carte)
		if not sg.is_empty():
			return sg
	if carte == 0:
		return {"id": "passa"}
	if prova_carte and randf() < 0.45 and p.get("_prove", 0) < 6:
		p._prove = p.get("_prove", 0) + 1
		var gioc = []
		for j in p.mano.size():
			if r.carta_giocabile(i, p.mano[j]):
				gioc.append(j)
		if not gioc.is_empty():
			return {"tipo": "carta", "carta": gioc[randi() % gioc.size()]}
	var s: String = p.pos
	# 0) soffocamento: prima di tutto l'ossigeno
	if (p.oss <= 1 or p.soffoca) and ok.has("tattico") and r.conta_gettoni(p, "O") > 0:
		return {"id": "tattico"}
	if (p.oss <= 1 or p.soffoca) and ok.has("oggetto"):
		for o in r.tutti_oggetti(p):
			if o.id in ["oxygen_tank", "heavy_oxygen_tank"] and r.oggetto_usabile(i, o):
				piano[i] = {"ogg": o.nome}
				return {"id": "oggetto", "_ogg": o.id}
	if (p.oss <= 2 or p.soffoca) and r.conta_gettoni(p, "O") == 0 and r.stanze[s].def.begins_with("lsc_") and ok.has("stanza") and not r.supporto_attivo(Mappa.sezione(s)) and not r.supporto_rimosso:
		piano[i] = {"stanza": "lsv"}
		return {"id": "stanza"}
	if (p.oss <= 2 or p.soffoca) and r.conta_gettoni(p, "O") == 0 and r.stanze[s].def == "landing_zone" and ok.has("stanza") and p.cintura.any(func(g): return g == null) and r.lz_scorte.O > 0:
		piano[i] = {"stanza": "rif"}
		return {"id": "stanza"}
	if r.lander == "volo" and r.lander_round > r.round + 1 and opz.get("anticipa", 1) == 2:
		var cl0 = _carta(r, i, ["chain_of_command", "fire_at_will", "officer_channel", "stay_calm", "lets_go", "piloting"])
		if cl0 >= 0:
			piano[i] = {"lander": true}
			return {"tipo": "carta", "carta": cl0}
	# il Lander è qui: salire a bordo prima di tutto
	if r.lander == "atterrato" and s == r.lander_stanza and not r.in_combattimento(i) and opz.get("sali", 1) == 1 and (opz.get("sali_presto", 0) == 1 or _strategia(r, i).get("motivo", "fuga") == "fuga"):
		# prima si ripuliscono i corridoi attorno: un Intruso che entra fa scendere tutti dal Lander
		if ok.has("raffica") and opz.get("pulisci", 1) == 1 and carte >= 3:
			var kb := ""
			var nb := 0
			for k in r.corridoi_di(s):
				if r.porta_chiusa(k):
					continue
				var n: int = r.intrusi_corr(k).size()
				if n > nb:
					nb = n
					kb = k
			if kb != "":
				piano[i] = {"raffica": kb}
				return {"id": "raffica"}
		if ok.has("stanza"):
			piano[i] = {"stanza": "sali"}
			return {"id": "stanza"}
		if r.stanze[s].guasto:
			var rz0 := _ripara(r, i, ok, carte, "stanza")
			if not rz0.is_empty():
				return rz0
	# nell'Incendio ogni turno costa 1 Salute: spegnerlo, uscirne, oppure fare una sola azione e passare
	if r.stanze[s].fuoco and opz.get("fuoco", 1) >= 1:
		for o in r.tutti_oggetti(p):
			if o.id in ["fire_extinguisher", "phosphates"] and r.oggetto_usabile(i, o) and ok.has("oggetto"):
				piano[i] = {"ogg": o.nome, "fuoco": true}
				return {"id": "oggetto"}
		var sali: bool = r.lander == "atterrato" and s == r.lander_stanza and ok.has("stanza")
		if sali:
			piano[i] = {"stanza": "sali"}
			return {"id": "stanza"}
		if not r.in_combattimento(i) and ok.has("muovi"):
			var best := ""
			var bv := 1e9
			# si esce dal fuoco nella direzione del proprio piano (niente avanti e indietro)
			var stf := _strategia(r, i)
			var kpiano := ""
			if stf.has("corr") and stf.corr in r.corridoi_di(s):
				kpiano = stf.corr
			elif stf.has("stanza") and stf.stanza != s:
				kpiano = _corr_verso(r, i, stf.stanza)
			if kpiano != "" and r.puo_attraversare(i, kpiano) and not r.porta_chiusa(kpiano) and r.intrusi_corr(kpiano).is_empty():
				var o3: String = r.altro_capo(kpiano, s)
				if not r.stanze.has(o3) or (not r.stanze[o3].fuoco and r.intrusi_in(o3).is_empty()):
					piano[i] = {"corr": kpiano}
					return _mossa(ok, carte)
			for k in r.corridoi_di(s):
				var o2: String = r.altro_capo(k, s)
				if not r.puo_attraversare(i, k) or r.porta_chiusa(k):
					continue
				var v := 0.0
				if r.stanze.has(o2):
					if r.stanze[o2].fuoco or not r.intrusi_in(o2).is_empty():
						continue
				elif opz.get("fuoco", 1) == 2:
					v += 5.0   # esplorare pur di uscire dal fuoco
				else:
					continue
				v += 4.0 * r.intrusi_corr(k).size() + (1.0 if r.corridoi[k].seg else 0.0)
				if v < bv:
					bv = v
					best = k
			if best != "":
				piano[i] = {"corr": best}
				return _mossa(ok, carte)
		if _azioni_round(r, i) >= 1 and not (p.oss <= 1 or p.soffoca):
			return {"id": "passa"}
	# 1) in combattimento: sparare, poi corpo a corpo o allontanarsi
	if r.in_combattimento(i):
		var nem: Array = r.intrusi_in(s)
		var regina_qui: bool = nem.any(func(x): return x.t == "regina")
		var arma_pronta: bool = r.armi(p).any(func(a): return r.arma_a_distanza_pronta(p, a))
		var troppi: bool = nem.size() >= 3 or (nem.size() >= 2 and r.stato_salute(p) != "sano")
		if regina_qui and (not arma_pronta or r.stato_salute(p) == "pesante") and opz.get("regina", 1) == 1:
			troppi = true
		if opz.get("regina", 1) == 0 and regina_qui:
			troppi = true
		if opz.get("fuggi", 0) == 3 and arma_pronta:
			troppi = false
		# lontano dal rifugio non si resta a fare corpo a corpo con la Regina o con troppi Intrusi
		var fuori: bool = s != Mappa.ATTERRAGGIO and r.stanze[s].sic < 2
		var fg: int = opz.get("fuggi", 0)
		if fg == 4 and fuori and ok.has("muovi") and (troppi or (regina_qui and not arma_pronta) or (not arma_pronta and not nem.all(func(x): return x.t in ["larva", "adulto"]))):
			var dove4 = _via_di_fuga(r, i)
			if dove4 != "":
				piano[i] = {"corr": dove4}
				return _mossa(ok, carte)
		if troppi and ok.has("muovi") and fg != 0 and fg != 4:
			var dove0 = _via_di_fuga(r, i)
			if dove0 != "":
				piano[i] = {"corr": dove0}
				return _mossa(ok, carte)
		# dalla Regina ci si allontana (i giocatori veri lo fanno una volta su quattro, e sempre se feriti)
		var vr: int = opz.get("via_regina", 0)
		if regina_qui and vr > 0 and ok.has("muovi") and (vr == 1 or r.stato_salute(p) != "sano" or not p.ferite.is_empty() or (vr == 3 and r.stanze[s].sic < 1)):
			var dq = _via_di_fuga(r, i)
			if dq != "":
				piano[i] = {"corr": dq}
				return _mossa(ok, carte)
		# non si combatte dentro un incendio
		if r.stanze[s].fuoco and opz.get("via_fuoco", 0) == 1 and ok.has("muovi") and nem.size() <= opz.get("via_fuoco_n", 1):
			var df = _via_di_fuga(r, i)
			if df != "":
				piano[i] = {"corr": df}
				return _mossa(ok, carte)
		if ok.has("sparo"):
			return {"id": "sparo"}
		var c = _carta(r, i, ["weak_spots", "hippocratic_oath", "forcing_fire", "taking_aim", "fast_reload"])
		if c >= 0:
			return {"tipo": "carta", "carta": c}
		if ok.has("tattico") and _ha_munizioni_da_caricare(r, p):
			return {"id": "tattico"}
		var rotta_c := _arma_da_riparare(r, p)
		if rotta_c != "" and opz.get("ripara", 1) == 1:
			var rc := _ripara(r, i, ok, carte, rotta_c)
			if not rc.is_empty():
				return rc
		var nemici: Array = r.intrusi_in(s)
		var solo_piccoli = nemici.all(func(x): return x.t in ["larva", "adulto"])
		if ok.has("corpo") and solo_piccoli and nemici.size() == 1 and r.stato_salute(p) == "sano":
			return {"id": "corpo"}
		if ok.has("muovi") and opz.get("fuggi", 0) != 0 and (opz.get("fuggi", 0) != 4 or fuori):
			var dove = _via_di_fuga(r, i)
			if dove != "":
				piano[i] = {"corr": dove}
				return _mossa(ok, carte)
		if ok.has("corpo") and (opz.get("corpo_solo_piccoli", 0) == 0 or solo_piccoli):
			return {"id": "corpo"}
		# niente corpo a corpo con Regina e Droni: ci si sgancia, se c'è una via libera
		if ok.has("muovi") and opz.get("corpo_solo_piccoli", 0) == 1:
			var dove9 = _via_di_fuga(r, i)
			if dove9 != "":
				piano[i] = {"corr": dove9}
				return _mossa(ok, carte)
		return {"id": "passa"}
	# fuoco: spegnerlo o uscire dalla stanza in fiamme
	if r.stanze[s].fuoco:
		for o in r.tutti_oggetti(p):
			if o.id in ["fire_extinguisher", "phosphates"] and r.oggetto_usabile(i, o) and ok.has("oggetto"):
				piano[i] = {"ogg": o.nome, "fuoco": true}
				return {"id": "oggetto"}
		if ok.has("muovi"):
			var best = ""
			for k in r.corridoi_di(s):
				var o2: String = r.altro_capo(k, s)
				if r.puo_attraversare(i, k) and r.stanze.has(o2) and not r.stanze[o2].fuoco and r.intrusi_in(o2).is_empty():
					best = k
					break
			if best != "":
				piano[i] = {"corr": best}
				return _mossa(ok, carte)
	# 2) emergenze: ossigeno e salute
	if (p.oss <= 3 or p.soffoca) and ok.has("tattico") and r.conta_gettoni(p, "O") > 0:
		return {"id": "tattico"}
	if r.stato_salute(p) != "sano" and ok.has("tattico") and r.conta_gettoni(p, "K") > 0:
		return {"id": "tattico"}
	if ok.has("oggetto"):
		for o in r.tutti_oggetti(p):
			if not r.oggetto_usabile(i, o):
				continue
			if o.id in ["medkit", "medical_stapler", "stimulants", "medkit_heavy"] and r.stato_salute(p) != "sano":
				piano[i] = {"ogg": o.nome}
				return {"id": "oggetto", "_ogg": o.id}
			if o.id in ["oxygen_tank", "heavy_oxygen_tank"] and p.oss <= 3:
				piano[i] = {"ogg": o.nome}
				return {"id": "oggetto", "_ogg": o.id}
	# ossigeno: riattivare il Supporto vitale della propria Sezione
	var sez = Mappa.sezione(s)
	if not r.supporto_attivo(sez) and not r.supporto_rimosso and p.oss <= 5:
		var lsc = _stanza_def(r, "lsc_" + sez.to_lower())
		if lsc == s and ok.has("stanza") and not r.stanze[s].guasto:
			piano[i] = {"stanza": "lsv"}
			return {"id": "stanza"}
		if lsc == s and r.stanze[s].guasto:
			var cr = _carta(r, i, ["fast_repairs", "repairs"])
			if cr >= 0 and r.carte_pagabili(p).size() >= 2:
				piano[i] = {"guasto": true}
				return {"tipo": "carta", "carta": cr}
			for o in r.tutti_oggetti(p):
				if o.id in ["tools", "duct_tape"] and ok.has("oggetto"):
					piano[i] = {"ogg": o.nome, "guasto": true}
					return {"id": "oggetto"}
		# ricaricare la Cintura con l'Ossigeno della Zona d'atterraggio
		if p.oss <= 3 and r.conta_gettoni(p, "O") == 0:
			if s == Mappa.ATTERRAGGIO and ok.has("stanza") and r.lz_scorte.O > 0:
				piano[i] = {"stanza": "rif"}
				return {"id": "stanza"}
			if _distanza(r, i, Mappa.ATTERRAGGIO) <= p.oss + 1 and ok.has("muovi"):
				var kz = _corr_verso(r, i, Mappa.ATTERRAGGIO)
				if kz != "":
					piano[i] = {"corr": kz}
					return _mossa(ok, carte)
		var lsc_ok: bool = lsc != "" and (not r.stanze[lsc].guasto or _puo_riparare(r, i))
		if lsc_ok and ok.has("muovi") and _distanza(r, i, lsc) <= p.oss:
			var k = _corr_verso(r, i, lsc)
			if k != "":
				piano[i] = {"corr": k}
				return _mossa(ok, carte)
		# raggiungere la stanza più vicina di una Sezione con aria respirabile
		if p.oss <= 3 and ok.has("muovi"):
			var bd = 99
			var bk = ""
			for s2 in r.stanze:
				if r.stanza_scoperta(s2) and r.supporto_attivo(Mappa.sezione(s2)):
					var d = _distanza(r, i, s2)
					if d < bd:
						bd = d
						bk = _corr_verso(r, i, s2)
			if bk != "":
				piano[i] = {"corr": bk}
				return _mossa(ok, carte)
	# ricaricare un'arma scarica
	if ok.has("tattico") and _ha_munizioni_da_caricare(r, p) and not r.armi(p).any(func(a): return r.arma_a_distanza_pronta(p, a)):
		return {"id": "tattico"}
	# gravemente ferito: curarsi
	if r.stato_salute(p) == "pesante" or p.ferite.size() >= 2:
		for id in ["emergency", "surgery"]:
			var cura = _stanza_def(r, id)
			if cura == "":
				continue
			if cura == s and ok.has("stanza") and not r.stanze[s].guasto:
				return {"id": "stanza"}
			var kc = _corr_verso(r, i, cura)
			if kc != "" and ok.has("muovi"):
				piano[i] = {"corr": kc}
				return _mossa(ok, carte)
	# segnalini Sicurezza prima delle raffiche (gli Eventi colpiscono chi non ne ha)
	if opz.get("sicprima", 0) >= 1 and ok.has("sicurezza") and r.stanze[s].sic < opz.get("sicprima", 0) and carte >= 1:
		return {"id": "sicurezza"}
	# anticipare il Lander: ogni carta che lo sposta lo fa arrivare un round prima
	if r.lander == "volo" and r.lander_round > r.round + 1 and opz.get("anticipa", 1) == 1 and ultimo_ritardo < r.round - 1 and r.lander_round - 1 > opz.get("anticipa_da", 3) and not (opz.get("coop_attesa", 1) == 1 and r.round < 12 and not _niente_da_fare(r, i)):
		var cl = _carta(r, i, ["chain_of_command", "fire_at_will", "officer_channel", "stay_calm", "lets_go", "piloting"])
		if cl >= 0:
			piano[i] = {"lander": true}
			return {"tipo": "carta", "carta": cl}
	# ritardare il Lander: chi ha ancora lavoro per il compito/obiettivo guadagna tempo
	if r.lander == "volo" and opz.get("ritarda", 0) == 1 and r.lander_round <= r.round + 2 and r.lander_round < opz.get("ritarda_max", 11) and not _niente_da_fare(r, i) and r.stato_salute(p) != "pesante":
		var cr = _carta(r, i, ["chain_of_command", "fire_at_will", "officer_channel", "stay_calm", "lets_go", "piloting"])
		if cr >= 0:
			piano[i] = {"lander": true, "dir": 1}
			ultimo_ritardo = r.round
			return {"tipo": "carta", "carta": cr}
	# granate: nei corridoi con la Regina o con almeno 2 Intrusi
	if ok.has("tattico") and r.conta_gettoni(p, "G") > 0 and opz.get("granate", 1) == 1:
		var kg := ""
		var ng := 0
		for k in r.corridoi_di(s):
			if r.porta_chiusa(k):
				continue
			var n: int = r.intrusi_corr(k).size()
			if r.intrusi_corr(k).any(func(x): return x.t == "regina"):
				n += 4
			if n > ng:
				ng = n
				kg = k
		if kg != "" and ng >= 2:
			piano[i] = {"granata": kg}
			return {"id": "tattico"}
	# 3) nemici nei corridoi vicini: raffica (tenendo una riserva per sparare nelle stanze)
	if ok.has("raffica"):
		var mun := _munizioni(r, p)
		var bk := ""
		var bn := 0
		for k in r.corridoi_di(s):
			if r.porta_chiusa(k):
				continue
			var n: int = r.intrusi_corr(k).size()
			if opz.get("regina", 1) == 1 and r.intrusi_corr(k).any(func(x): return x.t == "regina"):
				n += 3
			if n > bn:
				bn = n
				bk = k
		var soglia: int = 1 if mun >= 4 else (2 if mun >= 2 else 3)
		if opz.get("raffica", 1) == 0:
			soglia = 1
		# l'ultimo colpo resta nell'arma: sparare nelle stanze non consuma Munizioni, ma serve un'arma carica
		if opz.get("riserva", 1) == 1 and mun <= 1:
			soglia = 99
		if bk != "" and bn >= soglia:
			piano[i] = {"raffica": bk}
			return {"id": "raffica"}
	# come i giocatori veri: perquisire spesso (ogni perquisizione è un oggetto: munizioni, cure, armature)
	var cs: int = opz.get("cerca_spesso", 0)
	if cs > 0 and r.icone_oggetto(s) != "" and carte >= opz.get("cerca_carte", 2) and r.intrusi_in(s).is_empty():
		var chc := "c%d:%s:%d" % [i, s, r.round]
		var libero := true
		for k9 in r.corridoi_di(s):
			if not r.porta_chiusa(k9) and not r.intrusi_corr(k9).is_empty():
				libero = false
		if libero and cercate.get(chc, 0) < cs:
			var c9 = _carta(r, i, ["search"])
			if c9 >= 0:
				cercate[chc] = cercate.get(chc, 0) + 1
				cercate[str(i) + s] = true
				return {"tipo": "carta", "carta": c9}
	# APERTURA come i giocatori veri: nei primi round il campo base è il Controllo supporto vitale A
	# (lo si trova, lo si accende, ci si mette la Sicurezza e si perquisisce), poi si parte armati
	var ap: int = opz.get("apertura", 0)
	tieni_cerca = ap > 0 and r.round <= ap + 1
	if ap > 0 and r.round <= ap and r.intrusi_in(s).is_empty() and i < opz.get("apertura_n", 9) and not r.in_combattimento(i):
		var lsa := _stanza_def(r, "lsc_a")
		var libero := func(k9): return k9 != "" and r.intrusi_corr(k9).is_empty()
		if lsa == "":
			if ok.has("muovi") and not _tutte_scoperte(r, "A"):
				var e9 := _esplorazione_sez(r, i, "A")
				if not e9.is_empty() and libero.call(e9.corr):
					piano[i] = {"corr": e9.corr}
					return _mossa(ok, carte)
		elif s != lsa:
			if ok.has("muovi") and r.intrusi_in(lsa).is_empty() and not r.stanze[lsa].fuoco:
				var k8 = _corr_verso(r, i, lsa)
				if libero.call(k8):
					piano[i] = {"corr": k8}
					return _mossa(ok, carte)
		else:
			if ok.has("stanza") and _stanza_utile(r, i):
				return {"id": "stanza"}
			var c8 = _carta(r, i, ["search"])
			if c8 >= 0 and r.icone_oggetto(s) != "":
				return {"tipo": "carta", "carta": c8}
			if opz.get("apertura_resta", 1) == 1:
				return _passa_o_difendi(r, i, ok, carte)
	# come i giocatori veri: con Perquisizione in mano si va a frugare nella stanza con oggetti più vicina
	var cv: int = opz.get("cerca_vai", 0)
	if cv > 0 and r.intrusi_in(s).is_empty() and carte >= opz.get("cerca_vai_carte", 3) and r.round <= opz.get("cerca_vai_fino", 9):
		var cq = _carta(r, i, ["search"])
		if cq >= 0:
			var quieto := true
			for k9 in r.corridoi_di(s):
				if not r.porta_chiusa(k9) and not r.intrusi_corr(k9).is_empty():
					quieto = false
			if r.icone_oggetto(s) != "":
				if quieto or opz.get("cerca_vai_quieto", 1) == 0:
					return {"tipo": "carta", "carta": cq}
			elif ok.has("muovi") and quieto:
				var best := ""
				var bd := 99
				for s2 in r.stanze.keys():
					if s2 == s or r.icone_oggetto(s2) == "" or not r.intrusi_in(s2).is_empty() or r.stanze[s2].fuoco:
						continue
					var d2: int = _distanza(r, i, s2)
					if d2 <= cv and d2 < bd:
						bd = d2
						best = s2
				if best != "":
					var kv = _corr_verso(r, i, best)
					if kv != "" and r.intrusi_corr(kv).is_empty():
						piano[i] = {"corr": kv}
						return _mossa(ok, carte)
	# 4) piano strategico: lavoro assegnato, oppure fuga
	var st := _strategia(r, i)
	# riparazioni: la propria arma, e la stanza dove si aspetta il Lander
	if opz.get("ripara", 1) == 1:
		var rotta := _arma_da_riparare(r, p)
		if rotta != "":
			var rp := _ripara(r, i, ok, carte, rotta)
			if not rp.is_empty():
				return rp
		if r.stanze[s].guasto and r.stanze[s].def == "landing_zone" and r.lander in ["volo", "atterrato"]:
			var rz := _ripara(r, i, ok, carte, "stanza")
			if not rz.is_empty():
				return rz
	if opz.get("debug", 0) == 1 and not r.has_meta("clone"):
		print("      [IA] %s in %s: %s  lavori=%s ass=%s" % [p.nome, r.nome_stanza(s), st, _lavori(r, i).map(func(w): return w.id), _assegna(r, i).keys()])
	var minacce = r.corridoi_di(s).any(func(k): return not r.porta_chiusa(k) and (not r.intrusi_corr(k).is_empty() or r.corridoi[k].seg))
	# curarsi se si è vicini a un Pronto soccorso / Sala operatoria
	if (r.stato_salute(p) != "sano" or not p.ferite.is_empty() or p.larva) and st.get("motivo", "") != "fuga":
		for id in (["surgery"] if p.larva else ["emergency", "surgery"]):
			var cura = _stanza_def(r, id)
			if cura == "" or r.stanze[cura].guasto:
				continue
			if cura == s and ok.has("stanza"):
				return {"id": "stanza"}
			if _costo_verso(r, i, cura) <= 3.5:
				var kc = _corr_verso(r, i, cura)
				if kc != "" and ok.has("muovi"):
					piano[i] = {"corr": kc}
					return _mossa(ok, carte)
	# prima di una spedizione (Lander perso): cintura piena, soprattutto Ossigeno
	if opz.get("prepara", 1) == 1 and not _lander_possibile(r) and r.stanze[s].def == "landing_zone" and ok.has("stanza") and not r.stanze[s].guasto:
		if p.cintura.any(func(g): return g == null) and _scorte_lz(r):
			piano[i] = {"stanza": "rif"}
			return {"id": "stanza"}
	# sortita: dopo aver esplorato si torna al riparo nello stesso turno
	var rit: Dictionary = ritorno.get(i, {})
	if opz.get("sortita", 0) == 1 and not rit.is_empty() and rit.round == r.round and s != rit.da and r.stanze.has(rit.da) and not r.in_combattimento(i) and ok.has("muovi"):
		ritorno.erase(i)
		var resta := false
		var kr := ""
		for k in r.corridoi_di(s):
			if r.altro_capo(k, s) == rit.da and not r.porta_chiusa(k) and r.puo_attraversare(i, k):
				kr = k
		if kr != "" and not resta and r.intrusi_in(rit.da).is_empty() and r.intrusi_corr(kr).is_empty() and r.stanze[rit.da].sic >= 1:
			piano[i] = {"corr": kr}
			return {"id": "muovi"}
	if not st.is_empty():
		var meta: String = st.stanza
		if meta == s:
			if st.has("corr"):
				piano[i] = {"corr": st.corr}
				if r.inesplorato(st.corr):
					var chiave_e = "%d:%d" % [i, r.round]
					esplorate[chiave_e] = esplorate.get(chiave_e, 0) + 1
					if (str(st.get("motivo", "")).begins_with("esplora") or (str(st.get("motivo", "")).begins_with("giro") and opz.get("giro_torna", 1) == 1)) and _azioni_round(r, i) % 2 == 0 and not st.get("squadra", false):
						ritorno[i] = {"da": s, "round": r.round}
				return _mossa(ok, carte)
			if st.get("attendi", false) and (r.lander != "atterrato" or st.get("motivo", "") in ["scorta", "segue", "fortino", "aspetta_scorta"]):
				# aspettare il Lander al riparo
				var vuoti: int = p.cintura.filter(func(g): return g == null).size()
				var poca_aria: bool = not r.supporto_attivo(Mappa.sezione(s)) and r.conta_gettoni(p, "O") < 2
				if vuoti >= 1 and (vuoti >= 2 or poca_aria) and ok.has("stanza") and r.stanze[s].def == "landing_zone" and _scorte_lz(r):
					piano[i] = {"stanza": "rif"}
					return {"id": "stanza"}
				return _passa_o_difendi(r, i, ok, carte)
			if ok.has("stanza"):
				if st.get("uso", "") != "":
					piano[i] = {"stanza": st.uso}
				return {"id": "stanza"}
			if r.stanze[s].guasto:
				var cr = _carta(r, i, ["fast_repairs", "repairs"])
				if cr >= 0 and r.carte_pagabili(p).size() >= 2:
					piano[i] = {"guasto": true}
					return {"tipo": "carta", "carta": cr}
				for o in r.tutti_oggetti(p):
					if o.id in ["tools", "duct_tape"] and ok.has("oggetto") and r.oggetto_usabile(i, o):
						piano[i] = {"ogg": o.nome, "guasto": true}
						return {"id": "oggetto"}
		elif meta != "" and ok.has("muovi"):
			# perquisire prima di partire, se c'è tempo e la stanza è tranquilla
			if not minacce and st.get("motivo", "") != "fuga" and not cercate.has(str(i) + s) and r.icone_oggetto(s) != "":
				var c0 = _carta(r, i, ["search"])
				if c0 >= 0:
					cercate[str(i) + s] = true
					return {"tipo": "carta", "carta": c0}
			var k = _corr_verso(r, i, meta)
			if k != "":
				piano[i] = {"corr": k}
				return _mossa(ok, carte)
	# 5) usare la stanza se utile
	if ok.has("stanza") and _stanza_utile(r, i):
		return {"id": "stanza"}
	# 6) perquisire
	if not cercate.has(str(i) + s) and r.icone_oggetto(s) != "":
		var c = _carta(r, i, ["search"])
		if c >= 0:
			cercate[str(i) + s] = true
			return {"tipo": "carta", "carta": c}
	# 7) mettere in sicurezza e aspettare
	return _passa_o_difendi(r, i, ok, carte)

## prima di passare: segnalini Sicurezza se ci sono minacce attorno
func _passa_o_difendi(r, i: int, ok: Dictionary, carte: int) -> Dictionary:
	var s: String = r.pg[i].pos
	var minaccia := 0
	for k in r.corridoi_di(s):
		if r.porta_chiusa(k):
			continue
		if not r.intrusi_corr(k).is_empty():
			minaccia += 2
		elif r.corridoi[k].seg:
			minaccia += 1
	# risparmiare Ossigeno: ogni turno in più costa 1 Ossigeno senza Supporto vitale;
	# alla seconda azione del turno si passa invece di dover giocare un altro turno
	var aria_opz: int = opz.get("aria", 0)
	if aria_opz > 0 and _azioni_round(r, i) % 2 == 1 and not r.supporto_attivo(Mappa.sezione(s)) and not r.in_combattimento(i):
		if aria_opz == 2 or r.stanze[s].sic >= aria_opz - 1 + 1 or minaccia == 0:
			return {"id": "passa"}
	# Mantenere la posizione: con 2 segnalini Sicurezza si pescano 2 carte
	if opz.get("altrecarte", 1) == 1 and r.stanze[s].sic >= 2:
		var ch = _carta(r, i, ["hold_position"])
		if ch >= 0:
			return {"tipo": "carta", "carta": ch}
	# Riposo: via le Contaminazioni che intasano la mano (e scopre una Larva in tempo)
	if opz.get("altrecarte", 1) == 1 and not r.in_combattimento(i):
		var nc: int = r.pg[i].mano.filter(func(c): return c.k == "contam").size()
		if nc >= 2:
			var cr = _carta(r, i, ["rest"])
			if cr >= 0:
				return {"tipo": "carta", "carta": cr}
	# carte Sicurezza: 2 segnalini con una carta, oppure rinforzare un corridoio (Rumore 0: niente irruzioni)
	if opz.get("cartesic", 1) == 1 and not r.in_combattimento(i):
		var cs = _carta(r, i, ["secure_ce", "secure", "basic_secure"])
		if cs >= 0:
			var idc: String = r.pg[i].mano[cs].id
			var extra: int = 1 if idc == "basic_secure" else 0
			if r.stanze[s].sic <= 1 and carte >= 1 + extra and not def_no_sic(r, s):
				piano[i] = {"sec": "s"}
				return {"tipo": "carta", "carta": cs}
			var kr := ""
			var vr := 0
			for k in r.corridoi_di(s):
				var c: Dictionary = r.corridoi[k]
				if c.rinf or c.get("hib", false) or not r.intrusi_corr(k).is_empty() or r.porta_chiusa(k):
					continue
				var v: int = 1 + (2 if c.seg else 0) + (1 if r.inesplorato(k) else 0)
				if v > vr:
					vr = v
					kr = k
			var extra_r: int = 0 if idc == "secure_ce" else 1
			if kr != "" and carte >= 1 + extra_r:
				piano[i] = {"sec": "r", "rinf": kr}
				return {"tipo": "carta", "carta": cs}
	# chiudere una Porta verso un corridoio pericoloso (assorbe un'irruzione)
	if opz.get("porte", 1) == 1 and minaccia > 0 and not r.in_combattimento(i):
		var kp := ""
		for k in r.corridoi_di(s):
			var c: Dictionary = r.corridoi[k]
			if c.porta_slot and c.porta == "" and c.porta_lato == s and (not r.intrusi_corr(k).is_empty() or c.seg):
				kp = k
				break
		if kp != "":
			var cr = _carta(r, i, ["fast_repairs"])
			if cr < 0 and carte >= 2:
				cr = _carta(r, i, ["repairs"])
			if cr >= 0:
				piano[i] = {"porta": kp}
				return {"tipo": "carta", "carta": cr}
			for o in r.tutti_oggetti(r.pg[i]):
				if o.id == "tools" and ok.has("oggetto") and r.oggetto_usabile(i, o):
					piano[i] = {"porta": kp, "ogg": o.nome}
					return {"id": "oggetto"}
	var voluti: int = 0 if minaccia == 0 else (1 if minaccia <= 1 else (2 if minaccia <= 3 else 3))
	if opz.get("sic", 1) == 0:
		voluti = 1 if carte >= 2 else 0
	voluti = maxi(voluti, opz.get("sicmin", 3))
	if ok.has("sicurezza") and r.stanze[s].sic < voluti and carte >= 1:
		return {"id": "sicurezza"}
	return {"id": "passa"}

## ha un modo per aprire o distruggere una Porta (carte in mano oppure oggetti)
func _puo_aprire(r, i: int) -> bool:
	var p: Dictionary = r.pg[i]
	for c in p.mano:
		if c.k == "azione" and c.id in ["repairs", "fast_repairs", "demolition"]:
			return true
	for o in r.tutti_oggetti(p):
		if o.id in ["tools", "entrenching_tool"]:
			return true
	return false

## apre (o distrugge) la Porta chiusa del Corridoio k
func _apri_porta(r, i: int, k: String, ok: Dictionary, carte: int) -> Dictionary:
	var cr = _carta(r, i, ["fast_repairs", "demolition"])
	if cr < 0 and carte >= 2:
		cr = _carta(r, i, ["repairs"])
	if cr >= 0:
		piano[i] = {"porta": k}
		return {"tipo": "carta", "carta": cr}
	for o in r.tutti_oggetti(r.pg[i]):
		if o.id in ["tools", "entrenching_tool"] and ok.has("oggetto") and r.oggetto_usabile(i, o):
			piano[i] = {"porta": k, "ogg": o.nome}
			return {"id": "oggetto"}
	return {}

func _mossa(ok: Dictionary, carte: int) -> Dictionary:
	# una Porta chiusa sul percorso: prima la si apre
	if _r != null and piano.get(_i, {}).has("corr") and _r.corridoi.has(piano[_i].corr) and _r.porta_chiusa(piano[_i].corr):
		var ap := _apri_porta(_r, _i, piano[_i].corr, ok, carte)
		if not ap.is_empty():
			return ap
		return {"id": "passa"} if ok.has("passa") else {}
	# carte che fanno muovere senza Rumore o senza attacchi
	if opz.get("speciali", 1) == 1 and _r != null and piano.get(_i, {}).has("corr"):
		var sp := _mossa_speciale(_r, _i, ok, carte, piano[_i].corr)
		if not sp.is_empty():
			return sp
	# Sangrevores: attraversare le Ombre senza cautela fa pescare una carta Ombra
	if _r != null and _r.sang() and ok.has("cauto") and piano.get(_i, {}).has("corr") and _r.ombre(piano[_i].corr) >= opz.get("ombre_cauto", 1):
		return {"id": "cauto"}
	if ok.has("cauto") and carte >= 2 + opz.get("cauto", 0):
		return {"id": "cauto"}
	return {"id": "muovi"}

func _mossa_speciale(r, i: int, ok: Dictionary, carte: int, k: String) -> Dictionary:
	var p: Dictionary = r.pg[i]
	var dest: String = r.altro_capo(k, p.pos)
	var esplorato: bool = not r.inesplorato(k)
	var vuoto: bool = r.intrusi_corr(k).is_empty()
	var in_comb: bool = r.in_combattimento(i)
	# UAV: esplora al posto del personaggio
	if not esplorato and not r.uav.is_empty():
		var cu = _carta(r, i, ["uav_exploration"])
		if cu >= 0 and r.uav.pos == p.pos and not in_comb:
			piano[i] = {"uav": "e", "corr": k}
			return {"tipo": "carta", "carta": cu}
	if esplorato:
		# raggiungere l'UAV senza Rumore
		if not r.uav.is_empty() and r.uav.pos == dest:
			var cd = _carta(r, i, ["defense_systems"])
			if cd >= 0:
				piano[i] = {"uav": "v", "corr": k}
				return {"tipo": "carta", "carta": cd}
		if not in_comb:
			var cq = _carta(r, i, ["move_quietly"])
			if cq >= 0:
				return {"tipo": "carta", "carta": cq}
	if vuoto and carte >= 2:
		var ct = _carta(r, i, ["tactical_retreat"])
		if ct >= 0 and _munizioni(r, p) >= 2:
			piano[i]["solo"] = true
			return {"tipo": "carta", "carta": ct}
	if not vuoto:
		var cb = _carta(r, i, ["breakthrough"])
		if cb >= 0:
			piano[i]["sfonda"] = true
			return {"tipo": "carta", "carta": cb}
	if in_comb:
		var cc = _carta(r, i, ["duck_and_cover"])
		if cc >= 0 and carte >= 2:
			return {"tipo": "carta", "carta": cc}
	return {}

func _puo_riparare(r, i: int) -> bool:
	if _carta(r, i, ["fast_repairs", "repairs"]) >= 0:
		return true
	for o in r.tutti_oggetti(r.pg[i]):
		if o.id in ["tools", "duct_tape"]:
			return true
	return false

## unità di munizioni disponibili (armi a distanza + Cintura)
func _munizioni(r, p: Dictionary) -> int:
	var n: int = 2 * r.conta_gettoni(p, "M")
	for a in r.armi(p):
		if "distanza" in a.tratti and not a.guasto:
			n += r.munizioni_arma(p, a)
	return n

func _ha_munizioni_da_caricare(r, p: Dictionary) -> bool:
	if r.conta_gettoni(p, "M") == 0:
		return false
	for a in r.armi(p):
		if "distanza" in a.tratti and a.gettoni.any(func(g): return g == null):
			return true
	return false

func _via_di_fuga(r, i: int) -> String:
	var s: String = r.pg[i].pos
	var best = ""
	var bv = -99
	for k in r.corridoi_di(s):
		if not r.puo_attraversare(i, k):
			continue
		var o: String = r.altro_capo(k, s)
		var v = 0
		v -= r.intrusi_corr(k).size() * 5
		if r.stanze.has(o):
			v -= r.intrusi_in(o).size() * 4
			v += 2
			if opz.get("fuga_rifugio", 1) == 1:
				v += mini(r.stanze[o].sic, 2) - (3 if r.stanze[o].fuoco else 0)
				if o == Mappa.ATTERRAGGIO:
					v += 2
		elif opz.get("fuga_rifugio", 1) == 1:
			v -= 6   # scappare esplorando è peggio
		if v > bv:
			bv = v
			best = k
	return best

func _carta(r, i: int, ids: Array) -> int:
	var p: Dictionary = r.pg[i]
	for j in p.mano.size():
		var c: Dictionary = p.mano[j]
		if c.k == "azione" and c.id in ids and r.carta_giocabile(i, c) and not _vietata(i, {"tipo": "carta", "carta": j}):
			return j
	return -1

func _stanza_utile(r, i: int) -> bool:
	var p: Dictionary = r.pg[i]
	var s: String = p.pos
	var id: String = r.stanze[s].def
	var sez = Mappa.sezione(s)
	match id:
		"lsc_a", "lsc_b", "lsc_c":
			if not r.supporto_rimosso and not r.supporto[sez]:
				piano[i] = {"stanza": "lsv"}
				return true
			if id == "lsc_c" and not r.hib_attivo and r.round >= 2:
				piano[i] = {"stanza": "hib"}
				return true
		"server":
			return not p.dati
		"emergency":
			return r.stato_salute(p) != "sano" or not p.ferite.is_empty()
		"surgery":
			return p.larva or not p.ferite.is_empty()
		"armory", "military_lab":
			return r.conta_gettoni(p, "M") == 0 and p.cintura.any(func(g): return g == null)
		"landing_zone":
			if p.cintura.filter(func(g): return g == null).size() >= 3 and _scorte_lz(r):
				piano[i] = {"stanza": "rif"}
				return true
			return false
		"shelter":
			return not p.larva and p.mano.any(func(c): return c.k == "contam")
		"nest":
			return not r.nido_distrutto and p.uova == 0 and (r.modo == "coop" or (p.scelto >= 0 and p.obiettivi[p.scelto].cond in ["uovo", "nido_distrutto"]))
		"reactor":
			return r.compiti.any(func(c): return "reattore_spento" in c.cond) and not r.reattore_spento
	return false

# =====================================================================
#  Risposte alle domande del motore
# =====================================================================

func decidi(r, i: int, tipo: String, dati: Dictionary):
	_cp.clear()
	var pi: Dictionary = piano.get(i, {})
	match tipo:
		"si_no":
			var t: String = dati.testo
			if t.begins_with("Sostituire"):
				return false
			if t.find("perdi 1 Salute per scartarle tutte") >= 0:
				var ninf: int = r.infezioni_in_mano(r.pg[i]).size()
				return ninf >= opz.get("inf_scarta", 2) and r.pg[i].salute < 5
			if t.begins_with("Visione oscura"):
				return false
			if t.begins_with("Il tuo Re"):
				return r.pg[i].salute >= 3
			if t.begins_with("Sei sul Lander"):
				return _decolla(r, i)
			if t.begins_with("Sfondare"):
				return pi.get("sfonda", false)
			if t.begins_with("Armatura pesante"):
				return r.pg[i].salute < 5
			if t.find("Comando") >= 0:
				return false
			if t.begins_with("Risolverlo"):
				return false
			if t.begins_with("Scatto"):
				return false
			if t.find("per annullarla") >= 0:
				return r.modo != "coop" and randf() < 0.3
			if t.begins_with("Metabolismo rallentato") or t.find("perdi 1 Salute per ottenere") >= 0:
				return r.pg[i].oss <= 3 and r.stato_salute(r.pg[i]) == "sano"
			if t.find("spendi 1 Ossigeno per pescare") >= 0:
				return r.pg[i].oss >= 5
			if t.begins_with("Fucile di precisione"):
				return true
			if t.begins_with("Antiaereo"):
				return r.aa[0]
			if t.begins_with("Segnalini antiaereo"):
				return not r.aa[0]
			return true
		"carte":
			var p: Dictionary = r.pg[i]
			var filtro: Array = dati.get("filtro", [])
			if dati.get("passa", false):
				# passando scarta le Contaminazioni
				var l = []
				for j in filtro:
					if p.mano[j].k == "contam":
						l.append(j)
				return l
			var n: int = dati.get("n", 1)
			var ord = filtro.duplicate()
			ord.sort_custom(func(a, b): return _valore_carta(p.mano[a]) < _valore_carta(p.mano[b]))
			return ord.slice(0, n)
		"opzione":
			var op: Array = dati.opzioni
			if op.is_empty():
				return null
			var t: String = dati.get("testo", "")
			if pi.has("uav"):
				for o in op:
					if str(o.id) == pi.uav:
						return o.id
			if pi.get("solo", false) and t.begins_with("Porti con te"):
				return -1
			if pi.has("sec"):
				if t.begins_with("Quale Corridoio rinforzi"):
					for o in op:
						if str(o.id) == pi.get("rinf", ""):
							return o.id
					return op[0].id
				for o in op:
					if str(o.id) == pi.sec:
						return o.id
			if pi.has("lander"):
				if t.begins_with("In che direzione"):
					return pi.get("dir", -1)
				for o in op:
					if str(o.id) in ["lander", "l"]:
						return o.id
			if pi.has("porta"):
				for o in op:
					if str(o.get("corr", "")) == pi.porta:
						return o.id
				for o in op:
					if str(o.id) == "p":
						return o.id
			# corridoio pianificato
			if pi.has("corr"):
				for o in op:
					if o.get("corr", "") == pi.corr:
						return o.id
			if pi.has("raffica"):
				for o in op:
					if o.get("corr", "") == pi.raffica:
						return o.id
			if pi.has("ogg"):
				for o in op:
					if str(o.testo).begins_with(pi.ogg):
						return o.id
			if pi.has("guasto"):
				if pi.has("ripara"):
					for o in op:
						if str(o.id) == pi.ripara:
							return o.id
				for o in op:
					if str(o.id) in ["g", "stanza"]:
						return o.id
			if pi.has("fuoco"):
				for o in op:
					if str(o.id) in ["fuoco", "f"]:
						return o.id
			if pi.has("stanza"):
				for o in op:
					if str(o.id) == pi.stanza:
						return o.id
			if t.begins_with("Un ") and t.ends_with("ti attacca!"):
				for o in op:
					if o.id != "no":
						return o.id
			if t.begins_with("L'Intruso reagisce"):
				for o in op:
					if str(o.id) != "subisci" and o.testo.find("distrugge") < 0:
						return o.id
				return op[0].id
			if t.begins_with("Quale Oggetto tieni") or t.begins_with("Quale tieni"):
				var best = op[0].id
				var bv = -99
				for o in op:
					var v = _valore_oggetto(r, i, o.testo)
					if v > bv:
						bv = v
						best = o.id
				return best
			if t.begins_with("A chi spari") or t.begins_with("Chi attacchi") or t.begins_with("Quale Intruso"):
				var best = op[0].id
				var bc = -1
				for o in op:
					var x: Dictionary = r.intruso_da_id(o.id)
					if x.is_empty():
						continue
					var v: int = x.colpi * 3 + r.GRANDEZZA[x.t]
					if x.t == "regina":
						v += 8 if opz.get("regina", 1) == 1 else -20
					if v > bc:
						bc = v
						best = o.id
				return best
			if t.begins_with("In quale Corridoio") or t.begins_with("Quale Corridoio") or t.begins_with("Su quale"):
				var best = op[0].id
				var bn = -1
				for o in op:
					if not o.has("corr"):
						continue
					var n: int = r.intrusi_corr(o.corr).size()
					if n > bn:
						bn = n
						best = o.id
				return best
			if t.begins_with("In quale Corridoio respingi"):
				return op[op.size() - 1].id
			if t.begins_with("In quale Corridoio lanci la Granata") and pi.has("granata"):
				for o in op:
					if str(o.id) == pi.granata or str(o.get("corr", "")) == pi.granata:
						return o.id
			if t.begins_with("Quale segnalino usi"):
				var p: Dictionary = r.pg[i]
				if pi.has("granata") and not pi.get("granata_usata", false):
					for o in op:
						if str(o.testo).begins_with("Granata"):
							pi["granata_usata"] = true
							return o.id
				for o in op:
					var tt: String = o.testo
					if tt.begins_with("Ossigeno") and p.oss <= 3:
						return o.id
					if tt.begins_with("Medikit") and r.stato_salute(p) != "sano":
						return o.id
					if tt.begins_with("Munizioni") and _ha_munizioni_da_caricare(r, p):
						return o.id
				return -1
			if t.begins_with("Cintura tattica: scegli"):
				var n = int(t.substr(t.find("segnalino ") + 10, 1))
				var cint: String = ["OMKO", "MMOK", "MMMO", "MOOK", "MMOO", "MGOK", "MMGO", "MGGO", "GGOO", "MMMM", "MMGG", "GGOK", "GOOK", "GGKK", "GOKK"][int(opz.get("cintura", 8))]
				return cint[n - 1]
			if t.begins_with("Quale segnalino prendi"):
				var p: Dictionary = r.pg[i]
				var ids_ok: Array = op.map(func(o): return str(o.id))
				var aria: bool = r.supporto_attivo(Mappa.sezione(p.pos))
				var voglio := []
				if not aria and r.conta_gettoni(p, "O") < (3 if not _lander_possibile(r) else 2):
					voglio.append("O")
				if r.conta_gettoni(p, "M") == 0:
					voglio.append("M")
				if (r.stato_salute(p) != "sano" or not p.ferite.is_empty()) and r.conta_gettoni(p, "K") == 0:
					voglio.append("K")
				voglio.append_array(["O", "M", "K", "G"] if not aria else ["M", "K", "O", "G"])
				for v in voglio:
					if v in ids_ok:
						return v
				return op[0].id
			if t.begins_with("Quale Incendio spegni"):
				for o in op:
					if str(o.id) == r.lander_stanza:
						return o.id
				for o in op:
					if not r.pg_in(str(o.id)).is_empty():
						return o.id
				return op[0].id
			if t.begins_with("Armeria"):
				return "M" if r.conta_gettoni(r.pg[i], "M") < 2 else "fine"
			if t.begins_with("Controllo porte"):
				return "fine"
			if t.begins_with("Mani piene"):
				return op[op.size() - 1].id
			if t.begins_with("Dove va il Robot"):
				return "fine"
			if t.begins_with("Panico"):
				return op[op.size() - 1].id
			for o in op:
				if str(o.id) not in ["annulla", "fine", "-1"]:
					return o.id
			return op[0].id
	return null

func _valore_carta(c: Dictionary) -> int:
	if tieni_cerca and c.get("id", "") == "search":
		return 6
	match c.get("id", ""):
		"search", "rest":
			return 1
		"demolition", "repairs":
			return 0
		"chain_of_command":
			return 2
		"taking_aim", "weak_spots", "forcing_fire":
			return 5
	return 3

func _valore_oggetto(r, i: int, testo: String) -> int:
	var p: Dictionary = r.pg[i]
	var v = 1
	if testo.find("Ossigeno") >= 0 and p.oss <= 4:
		v += 4
	if testo.find("Salute") >= 0 and r.stato_salute(p) != "sano":
		v += 4
	if testo.find("Munizioni") >= 0:
		v += 2
	if testo.find("Granata") >= 0:
		v += 2
	return v
