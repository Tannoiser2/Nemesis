class_name Xyriani
extends Sangrevori
## Espansione «Xyrians»: una terza fazione imprevedibile che si aggiunge agli Intrusi (base o Neoflesh).
## Gli Xyrian stanno sempre nelle Stanze (tipo "Y" fra gli intrusi), gli Intrusi li ignorano, i Personaggi li trattano
## come Intrusi ma con loro non sono in Combattimento. Si muovono e agiscono con le carte Attivazione.

const NOME_XYR := "Xyrian"
const ITEM_XYR := ["xyr_stealth", "xyr_combat", "xyr_life"]

var xyr = false                 # espansione attiva
var tracce: Array = []          # Stanze con un segnalino Traccia
var xyr_morti = 0               # Xyrian uccisi (non tornano più)
var xyr_oggetti = {}            # Stanza -> numero di segnalini Oggetto Xyrian
var alleanza_stanza = ""        # Stanza con il segnalino «Alleanza disponibile»
var alleanza_pg = -1            # chi ha giurato alleanza (-1: nessuno)
var xyr_extra: Array = []       # parti aggiunte alla Fase Xyrian dagli Eventi ("caccia", "regina")
var stati_xyr: Array = []       # mazzo degli Status
var oggetti_xyr: Array = []     # mazzo degli Oggetti Xyrian
var compito_xyr = false         # «Nuovi ordini»: un Personaggio con un Oggetto Xyrian deve fuggire

func xyriani() -> Array:
	return intrusi.filter(func(x): return x.get("tipo", "") == "Y")

func xyriani_in(s: String) -> Array:
	return intrusi.filter(func(x): return x.get("tipo", "") == "Y" and x.st == s)

func nome_x(x: Dictionary) -> String:
	if x.get("tipo", "") == "Y":
		return NOME_XYR + (" ferito" if x.get("ferito", false) else "")
	return super(x)

func prepara(scelte: Array, opzioni: Dictionary) -> void:
	super(scelte, opzioni)
	xyr = opzioni.get("xyrian", false)
	if not xyr:
		return
	var X: Dictionary = D.xyrian
	# 3 carte Esplorazione Xyrian nel mazzo (mai in cima) e 1 Evento Xyrian a caso nel mazzo Eventi
	for c in X.esplorazione:
		var cc: Dictionary = copia(c)
		cc.xyr = true
		mazzi.esplorazione.insert(1 + rng.randi_range(0, mazzi.esplorazione.size() - 1), cc)
	var ev: Dictionary = copia(X.eventi[rng.randi_range(0, X.eventi.size() - 1)])
	ev.xyr = true
	mazzi.eventi.insert(1 + rng.randi_range(0, mazzi.eventi.size() - 1), ev)
	mazzi.attivazioni = copia(X.attivazioni)
	mescola(mazzi.attivazioni)
	scarti.attivazioni = []
	stati_xyr = copia(X.stati)
	mescola(stati_xyr)
	oggetti_xyr = copia(X.oggetti)
	mescola(oggetti_xyr)
	info("Gli Xyrian si nascondono da qualche parte nella Struttura...", "intruso")

# =====================================================================
#  Il segnalino Xyrian nella sacca
# =====================================================================

func aggiungi_gettone_xyr() -> void:
	if not xyr or sacca.any(func(t): return t.t == "xyr"):
		return
	sacca.append({"t": "xyr", "n": 0})
	info("Il segnalino Xyrian entra nella sacca.", "intruso")

func pesca_sacca_xyr() -> Dictionary:
	var t = pesca_sacca()
	var giri = 0
	while not t.is_empty() and t.t == "xyr" and giri < 3:
		giri += 1
		await gettone_xyr()
		t = pesca_sacca()
	return t

func gettone_xyr() -> void:
	info("Dalla sacca esce il segnalino Xyrian!", "intruso")
	if not xyriani().is_empty():
		await attivazione_xyr()
	for s in tracce.duplicate():
		tracce.erase(s)
		await piazza_xyr(s)

func piazza_xyr(s: String) -> Dictionary:
	if xyriani().size() + xyr_morti >= 3:
		return {}
	var x = {"id": prossimo_id, "t": "adulto", "tipo": "Y", "st": s, "co": "", "colpi": 0, "ferito": false}
	prossimo_id += 1
	intrusi.append(x)
	info("Uno Xyrian emerge in %s." % nome_stanza(s), "intruso")
	cambiato.emit()
	return x

func metti_traccia(s: String) -> void:
	if not xyr or s == "" or tracce.has(s):
		return
	tracce.append(s)
	info("Tracce di Xyrian in %s." % nome_stanza(s), "intruso")

# =====================================================================
#  Regole generali: gli Intrusi li ignorano, non sono «Combattimento»
# =====================================================================

func in_combattimento(i: int) -> bool:
	if not xyr:
		return super(i)
	return intrusi_in(pg[i].pos).any(func(x): return x.get("tipo", "") not in ["X", "Y"])

func attacco(x: Dictionary, i: int) -> void:
	if x.get("tipo", "") == "Y":
		return
	var p: Dictionary = pg[i]
	await super(x, i)
	# Tecnologia da combattimento: chi sopravvive restituisce un colpo critico all'Intruso
	if xyr and p.stato == "attivo" and intrusi.has(x) and ha_armatura_xyr(p, "xyr_combat") and x.t != "regina":
		info("La tecnologia Xyrian di %s colpisce l'Intruso a morte." % p.nome, "uccisione")
		rimuovi_intruso(x)

func muovi_gruppo(gruppo: Array, attivatore := -1) -> void:
	gruppo = gruppo.filter(func(x): return x.get("tipo", "") != "Y")
	await super(gruppo, attivatore)

## Respingere uno Xyrian: va in una Stanza vicina (mai in un Corridoio)
func respingi(x: Dictionary, i: int) -> void:
	if x.get("tipo", "") != "Y":
		await super(x, i)
		return
	if not intrusi.has(x) or x.st == "":
		return
	var vic = stanze_vicine(x.st)
	if vic.is_empty():
		return
	var op = []
	for v in vic:
		op.append({"id": v, "testo": nome_stanza(v), "stanza": v})
	var v = await scegli_opzione(i, "In quale Stanza respingi lo Xyrian?", op)
	if v == null:
		return
	x.st = str(v)
	x.colpi = 0
	info("Lo Xyrian si ritira in %s." % nome_stanza(x.st))

func ha_armatura_xyr(p: Dictionary, id: String) -> bool:
	return p.armatura != null and p.armatura.get("id", "") == id and not p.armatura.get("guasto", false)

func rimuovi_intruso(x: Dictionary, perche := "muore") -> void:
	if x.get("tipo", "") != "Y":
		super(x, perche)
		return
	if perche == "muore" and not x.ferito:
		x.ferito = true
		x.colpi = 0
		info("Lo Xyrian sfugge alla morte per un soffio: è ferito.", "uccisione")
		return
	var s: String = x.st
	intrusi.erase(x)
	if perche == "muore":
		xyr_morti += 1
		xyr_oggetti[s] = xyr_oggetti.get(s, 0) + 1
		info("Uno Xyrian muore in %s: lascia un Oggetto Xyrian." % nome_stanza(s), "uccisione")
	else:
		info("Uno Xyrian %s." % perche, "intruso")

## combattimento rumoroso: chi infligge Colpi a uno Xyrian tira per il Rumore
func sparo(i: int, a: Dictionary, x: Dictionary, rilancio := false) -> void:
	var y: bool = x.get("tipo", "") == "Y"
	await super(i, a, x, rilancio)
	if y and pg[i].stato == "attivo":
		info("Il combattimento con lo Xyrian fa rumore.")
		await tiro_rumore(i)

func corpo_a_corpo(i: int, x: Dictionary, a = null, op_extra := {}) -> void:
	var y: bool = x.get("tipo", "") == "Y"
	await super(i, x, a, op_extra)
	if y and pg[i].stato == "attivo":
		info("Il combattimento con lo Xyrian fa rumore.")
		await tiro_rumore(i)

func tiro_rumore(i: int, scappa := false) -> void:
	if xyr and ha_armatura_xyr(pg[i], "xyr_stealth"):
		var v = DADO_RUMORE[rng.randi_range(0, 9)]
		dado.emit("rumore", v)
		if v is String:
			info("%s tira per il Rumore: PERICOLO." % pg[i].nome, "dado")
			await pericolo(i)
		else:
			info("La tecnologia furtiva Xyrian copre i passi di %s." % pg[i].nome, "dado")
		return
	await super(i, scappa)

func puo_attraversare(i: int, k: String) -> bool:
	if pg[i].get("stato_xyr", "") == "entangled":
		return false
	return super(i, k)

# =====================================================================
#  Status
# =====================================================================

func dai_status(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.get("stato_xyr", "") != "" or stati_xyr.is_empty():
		await aggiungi_ferita(i)
		return
	var c: Dictionary = stati_xyr.pop_front()
	p.stato_xyr = c.id
	p.stato_xyr_carta = c
	info("%s subisce uno Status: %s." % [p.nome, c.nome], "pericolo")
	carta.emit(c.img, "Status di " + p.nome)

func togli_status(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.get("stato_xyr", "") == "":
		return
	stati_xyr.append(p.stato_xyr_carta)
	mescola(stati_xyr)
	info("%s si libera dello Status %s." % [p.nome, p.stato_xyr_carta.nome])
	p.stato_xyr = ""
	p.erase("stato_xyr_carta")

func recupera_salute(i: int, n: int) -> void:
	super(i, n)
	if pg[i].get("stato_xyr", "") == "envenomed" and n > 0:
		togli_status(i)

## effetti del Passare (chiamata da Gioco.passa)
func passa_xyr(i: int) -> void:
	if not xyr:
		return
	var p: Dictionary = pg[i]
	match p.get("stato_xyr", ""):
		"marked":
			info("Gli Xyrian seguono il segno lasciato su %s." % p.nome, "intruso")
			for y in xyriani():
				await muovi_xyr_verso(y, p.pos, 2)
		"envenomed":
			info("Il veleno Xyrian brucia nelle vene di %s." % p.nome, "pericolo")
			perdi_salute(i, 1)
			perdi_ossigeno(i, 1)
	if ha_armatura_xyr(p, "xyr_life"):
		guadagna_ossigeno(i, 7)

# =====================================================================
#  Movimento degli Xyrian (da Stanza a Stanza, ignorano Porte e Intrusi)
# =====================================================================

func dist_stanze(da: String) -> Dictionary:
	var d = {da: 0}
	var coda = [da]
	while not coda.is_empty():
		var s: String = coda.pop_front()
		for v in stanze_vicine(s):
			if stanze.has(v) and not d.has(v) and not (v == Mappa.IBERNATORIO and not hib_scoperto):
				d[v] = d[s] + 1
				coda.append(v)
	return d

func muovi_xyr_verso(y: Dictionary, meta: String, passi: int) -> String:
	var ultima := ""
	for n in passi:
		if not intrusi.has(y) or y.st == meta or meta == "":
			break
		var dm = dist_stanze(meta)
		if not dm.has(y.st):
			break
		var opz = stanze_vicine(y.st).filter(func(v): return dm.has(v) and dm[v] == dm[y.st] - 1)
		if opz.is_empty():
			break
		opz.sort_custom(func(a, b): return stanze[a].num < stanze[b].num)
		var k := Mappa.chiave_corr(y.st, opz[0])
		# attraversando un Corridoio con Intrusi, lo Xyrian colpisce a morte il più grande
		var dentro = intrusi_corr(k).filter(func(x): return x.get("tipo", "") != "Y")
		if not dentro.is_empty():
			dentro.sort_custom(func(a, b): return GRANDEZZA[a.t] > GRANDEZZA[b.t])
			await critico_xyr(dentro[0])
		y.st = opz[0]
		ultima = y.st
	return ultima

func critico_xyr(x: Dictionary) -> void:
	if not intrusi.has(x):
		return
	if x.t == "regina":
		await colpi_regina(0, true, -1)
	elif x.get("tipo", "") == "Y":
		rimuovi_intruso(x)
	else:
		info("Uno Xyrian squarcia %s." % nome_x(x), "uccisione")
		rimuovi_intruso(x)

func pg_ignorati() -> Array:
	return [alleanza_pg] if alleanza_pg >= 0 else []

func pg_piu_vicino(s: String, ignora := []) -> String:
	var d = dist_stanze(s)
	var best := ""
	var bd := 999
	for p in pg:
		if p.stato != "attivo" or p.i in ignora or not d.has(p.pos):
			continue
		if d[p.pos] < bd:
			bd = d[p.pos]
			best = p.pos
	return best

## attacco di uno Xyrian a tutti nella sua Stanza: ai Personaggi uno Status (o altro), agli Intrusi un colpo critico
func attacco_xyr(y: Dictionary, contro_pg: String, ignora := []) -> void:
	if not intrusi.has(y):
		return
	var s: String = y.st
	for j in pg_in(s):
		if j in ignora:
			continue
		match contro_pg:
			"status":
				await dai_status(j)
			"status2":
				if pg[j].get("stato_xyr", "") == "" and not stati_xyr.is_empty():
					await dai_status(j)
				else:
					perdi_salute(j, 2)
			"perdi2":
				perdi_salute(j, 2)
	for x in intrusi_in(s).duplicate():
		if x.get("tipo", "") != "Y":
			await critico_xyr(x)

# =====================================================================
#  Carte Attivazione
# =====================================================================

func attivazione_xyr(ignora_extra := []) -> void:
	var c = pesca_da("attivazioni")
	if c == null:
		return
	info("ATTIVAZIONE XYRIAN", "evento")
	carta.emit(c.img, "Attivazione Xyrian")
	await pausa(0.4)
	var ignora: Array = pg_ignorati() + ignora_extra
	var con_pg = []
	var altri = []
	for y in xyriani():
		if y.ferito:
			# gli Xyrian feriti si riprendono invece di agire
			y.ferito = false
			info("Uno Xyrian ferito si riprende.")
			continue
		if pg_in(y.st).any(func(j): return not (j in ignora)):
			con_pg.append(y)
		else:
			altri.append(y)
	var torna := false
	if not con_pg.is_empty():
		for e in c.sopra:
			await effetto_xyr(e, con_pg, ignora)
	if not altri.is_empty():
		for e in c.altri:
			if e == "rimescola_carta":
				torna = true
				continue
			await effetto_xyr(e, altri, ignora)
	if c.get("rimescola_mazzo", false):
		mazzi.attivazioni.append(c)
		mazzi.attivazioni.append_array(scarti.attivazioni)
		scarti.attivazioni = []
		mescola(mazzi.attivazioni)
	elif torna:
		mazzi.attivazioni.append(c)
		mescola(mazzi.attivazioni)
	elif not c.get("rimossa", false):
		mazzi.attivazioni.append(c)   # in fondo al mazzo
	cambiato.emit()

func effetto_xyr(e: String, gruppo: Array, ignora: Array) -> void:
	gruppo = gruppo.filter(func(y): return intrusi.has(y) and y.st != "")
	match e:
		"trascina":
			for y in gruppo:
				var cs = ordina_corridoi(corridoi_di(y.st)).filter(func(k): return stanze.has(altro_capo(k, y.st)))
				if cs.is_empty():
					continue
				var k: String = cs[0]
				var dest = altro_capo(k, y.st)
				var chi = pg_in(y.st).filter(func(j): return not (j in ignora))
				if corridoi[k].porta_slot and corridoi[k].porta != "":
					corridoi[k].porta = "distrutta"
				y.st = dest
				info("Uno Xyrian trascina via %d Personaggi." % chi.size(), "pericolo")
				for j in chi:
					pg[j].pos = dest
				for j in chi:
					await tiro_rumore(j)
		"attacco_on":
			for y in gruppo:
				if supporto_attivo(Mappa.sezione(y.st)):
					await attacco_xyr(y, "status", ignora)
		"attacco":
			for y in gruppo:
				await attacco_xyr(y, "status", ignora)
		"attacco_s2":
			for y in gruppo:
				await attacco_xyr(y, "status2", ignora)
		"attacco2":
			for y in gruppo:
				await attacco_xyr(y, "perdi2", ignora)
		"rumore_larva":
			for y in gruppo:
				for k in corridoi_di(y.st):
					if intrusi_corr(k).is_empty() and not (corridoi[k].hib and not hib_scoperto):
						corridoi[k].seg = true
				for j in pg_in(y.st):
					if pg[j].larva:
						pg[j].larva = false
						perdi_salute(j, 2)
						info("Lo Xyrian strappa la Larva dal corpo di %s." % pg[j].nome, "pericolo")
		"tecnico":
			var tce := ""
			for s in stanze:
				if stanze[s].def == "technical_corridor_entrance":
					tce = s
			if tce != "":
				for y in gruppo:
					for j in pg_in(y.st):
						pg[j].pos = tce
					y.st = tce
				info("Gli Xyrian trascinano tutti all'Ingresso del corridoio tecnico.", "pericolo")
		"verso_pg":
			for y in gruppo:
				await muovi_xyr_verso(y, pg_piu_vicino(y.st, ignora), 1)
		"verso_lz2":
			for y in gruppo:
				await muovi_xyr_verso(y, Mappa.ATTERRAGGIO, 2)
		"lander_lz":
			var n = xyriani_in(Mappa.ATTERRAGGIO).size()
			if n > 0 and lander == "atterrato":
				lander = "distrutto"
				for p in pg:
					if p.stato == "lander":
						p.stato = "attivo"
						p.pos = Mappa.ATTERRAGGIO
				info("Gli Xyrian distruggono il Lander!", "morte")
			elif n > 0 and lander == "volo":
				lander_round = maxi(round + 1, lander_round - n)
				info("Gli Xyrian guidano il Lander: arriverà al round %d." % lander_round, "fuga")
		"verso_regina2":
			var q = regina_in_gioco()
			for y in gruppo:
				if not q.is_empty() and q.st != "":
					await muovi_xyr_verso(y, q.st, 2)
				else:
					await muovi_xyr_verso(y, pg_piu_vicino(y.st, ignora), 2)
		"regina_adiacenti":
			var q = regina_in_gioco()
			if not q.is_empty() and q.co != "":
				for s in Mappa.estremi(q.co):
					for y in xyriani_in(s):
						await critico_xyr(q)
		"verso_lz2_fuoco":
			for y in gruppo:
				var u = await muovi_xyr_verso(y, Mappa.ATTERRAGGIO, 2)
				if u != "":
					metti_fuoco(u)
		"lz_tattico":
			if not xyriani_in(Mappa.ATTERRAGGIO).is_empty():
				for t in lz_scorte:
					lz_scorte[t] = 0
				info("Gli Xyrian distruggono le scorte della Zona d'atterraggio.", "evento")
		"attacco_intrusi":
			for y in gruppo:
				for x in intrusi_in(y.st).duplicate():
					if x.get("tipo", "") != "Y":
						await critico_xyr(x)
		"guasti":
			for y in gruppo:
				metti_guasto(y.st)
				if robot.get("pos", "") == y.st:
					robot.guasto = true
		"raffreddamento":
			for y in gruppo:
				if stanze[y.st].def == "cooling" and not auto_rimossa and auto_round < 0:
					auto_round = round + 5
					info("Uno Xyrian manomette il raffreddamento: AUTODISTRUZIONE al round %d!" % auto_round, "morte")
		"navetta":
			for y in gruppo:
				if stanze[y.st].def == "escape_shuttle":
					intrusi.erase(y)
					info("Uno Xyrian ruba un posto sulla Navetta di salvataggio e se ne va.", "intruso")
		"nido":
			var nido := ""
			for s in stanze:
				if stanze[s].def == "nest":
					nido = s
			if nido != "":
				for y in gruppo:
					await muovi_xyr_verso(y, nido, 3)
				if not xyriani_in(nido).is_empty() and uova > 0:
					uova = maxi(0, uova - 2)
					info("Gli Xyrian distruggono 2 Uova nel Nido.", "evento")
					if uova <= 0:
						nido_distrutto = true
		"colpi_intrusi":
			for y in gruppo:
				for x in intrusi_in(y.st).duplicate():
					if x.get("tipo", "") != "Y":
						await infliggi(x, 1, -1)
		"supporto":
			for y in gruppo:
				var d: String = stanze[y.st].def
				if d.begins_with("lsc"):
					var sez = d.substr(4, 1).to_upper()
					if not supporto_rimosso:
						supporto[sez] = not supporto[sez]
						info("Uno Xyrian commuta il Supporto vitale della Sezione %s." % sez, "evento")
		"iber":
			var in_iber = gruppo.any(func(y): return y.st == Mappa.IBERNATORIO)
			if in_iber and not pg.any(func(p): return p.stato == "ibernato"):
				hib_attivo = false
				info("Uno Xyrian spegne l'Ibernatorio.", "evento")
			elif hib_scoperto:
				for y in gruppo:
					var prima: String = y.st
					for n in 2:
						var u = await muovi_xyr_verso(y, Mappa.IBERNATORIO, 1)
						if u != "":
							metti_guasto(u)
		"sicurezza_via":
			for y in gruppo:
				stanze[y.st].sic = 0
				for v in stanze_vicine(y.st):
					if stanze.has(v):
						stanze[v].sic = 0
		"attacco_regina_xyr":
			var q = regina_in_gioco()
			if not q.is_empty() and q.st != "":
				for y in xyriani_in(q.st):
					rimuovi_intruso(y)

# =====================================================================
#  Fase Xyrian (prima della carta Evento) ed Eventi Xyrian
# =====================================================================

func fase_xyr() -> void:
	if not xyr or xyriani().is_empty():
		return
	info("— Fase Xyrian —", "fase")
	await attivazione_xyr()
	aggiungi_gettone_xyr()
	var per_stanza = {}
	for y in xyriani():
		per_stanza[y.st] = per_stanza.get(y.st, []) + [y]
	for s in per_stanza:
		var l: Array = per_stanza[s]
		if l.size() > 1:
			l.sort_custom(func(a, b): return (1 if a.ferito else 0) * 10 + a.colpi < (1 if b.ferito else 0) * 10 + b.colpi)
			var y: Dictionary = l[0]
			intrusi.erase(y)
			metti_traccia(s)
			info("Uno Xyrian torna a nascondersi.")
	if "caccia" in xyr_extra and alleanza_pg >= 0 and pg[alleanza_pg].stato == "attivo":
		for y in xyriani():
			await muovi_xyr_verso(y, pg[alleanza_pg].pos, 2)
	if "regina" in xyr_extra:
		var q = regina_in_gioco()
		if not q.is_empty():
			var meta: String = q.st if q.st != "" else Mappa.estremi(q.co)[0]
			for y in xyriani():
				await muovi_xyr_verso(y, meta, 1)
			var n = 0
			for y in xyriani():
				if y.st == q.st or (q.co != "" and y.st in Mappa.estremi(q.co)):
					n += 1
			for k in n:
				await critico_xyr(q)
			if q.st != "":
				for y in xyriani_in(q.st):
					await infliggi(y, 1, -1)

func evento_xyr(c: Dictionary) -> void:
	info("EVENTO XYRIAN: %s" % c.nome, "evento")
	carta.emit(c.img, "Evento Xyrian")
	match c.id:
		"servant_hunt":
			metti_traccia(Mappa.IBERNATORIO)
			xyr_extra.append("caccia")
		"queen_tracking":
			metti_traccia(Mappa.IBERNATORIO)
			xyr_extra.append("regina")
		"new_commands":
			if xyriani().size() <= 2:
				await piazza_xyr(Mappa.IBERNATORIO)
			if round <= 5:
				compito_xyr = true
				info("Nuovi ordini: chi tiene l'Ordine ufficiale deve anche far fuggire almeno un Personaggio con un Oggetto Xyrian.", "evento")
	aggiungi_gettone_xyr()

## carta Esplorazione Xyrian pescata: effetto, poi si pesca la carta successiva
func esplorazione_xyr(c: Dictionary, da: String) -> String:
	info("Esplorazione: %s" % c.nome, "esplora")
	carta.emit(c.img, "Esplorazione Xyrian")
	aggiungi_gettone_xyr()
	if c.id == "traccia":
		metti_traccia(da)
		return ""
	return "comparsa"   # dopo l'esplorazione: 1 Xyrian e il segnalino Alleanza nella Stanza raggiunta

func dopo_esplorazione_xyr(s: String) -> void:
	await piazza_xyr(s)
	if alleanza_pg < 0:
		alleanza_stanza = s
		info("Accanto allo Xyrian c'è un segnale: l'Alleanza è possibile.", "intruso")

# =====================================================================
#  Azioni dei Personaggi legate agli Xyrian
# =====================================================================

func azioni_xyr(i: int) -> Array:
	var l = []
	if not xyr:
		return l
	var p: Dictionary = pg[i]
	var carte = carte_pagabili(p).size()
	if xyr_oggetti.get(p.pos, 0) > 0:
		l.append({"id": "xyr_oggetto", "testo": "Raccogli l'Oggetto Xyrian", "costo": 2, "ok": carte >= 2 and not in_combattimento(i)})
	if alleanza_stanza == p.pos and alleanza_pg < 0:
		l.append({"id": "xyr_alleanza", "testo": "Giura alleanza agli Xyrian", "costo": 1, "ok": carte >= 1})
	if alleanza_pg == i and not xyriani_in(p.pos).is_empty():
		l.append({"id": "xyr_comanda", "testo": "Guida gli Xyrian (scarta anche 1 Oggetto)", "costo": 1, "ok": carte >= 1 and not tutti_oggetti(p).is_empty()})
	if p.get("stato_xyr", "") == "entangled":
		l.append({"id": "xyr_libera", "testo": "Liberati dall'Intrappolamento (perdi 2 Salute)", "costo": 2, "ok": carte >= 2})
	return l

func esegui_xyr(i: int, id: String) -> bool:
	var p: Dictionary = pg[i]
	match id:
		"xyr_oggetto":
			if not await paga(i, 2):
				return false
			xyr_oggetti[p.pos] -= 1
			if not p.ferite.is_empty():
				await scarta_ferita(i)
			recupera_salute(i, 3)
			if oggetti_xyr.is_empty():
				return true
			var o: Dictionary = nuovo_oggetto(oggetti_xyr.pop_front())
			info("%s raccoglie la tecnologia Xyrian: %s." % [p.nome, o.nome], "esplora")
			await ottieni_oggetto(i, o)
			return true
		"xyr_alleanza":
			if not await paga(i, 1):
				return false
			alleanza_pg = i
			alleanza_stanza = ""
			info("%s giura alleanza agli Xyrian." % p.nome, "evento")
			carta.emit(D.xyrian.alleanza_img, "Alleanza di " + p.nome)
			return true
		"xyr_comanda":
			if not await paga(i, 1):
				return false
			var ogg = tutti_oggetti(p)
			var op = []
			for k in ogg.size():
				op.append({"id": k, "testo": ogg[k].nome})
			var k = await scegli_opzione(i, "Quale Oggetto offri agli Xyrian?", op)
			scarta_oggetto(i, ogg[int(k)])
			await attivazione_xyr([i])
			return true
		"xyr_libera":
			if not await paga(i, 2):
				return false
			perdi_salute(i, 2)
			togli_status(i)
			return true
	return false
