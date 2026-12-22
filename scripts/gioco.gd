class_name Gioco
extends Effetti
## Svolgimento della partita: round, fasi, turni dei personaggi e azioni base.

signal turno_di(i: int)

var azioni_base = [
	{"id": "muovi", "testo": "Muoviti", "costo": 1},
	{"id": "sicurezza", "testo": "Metti 1 segnalino Sicurezza", "costo": 1, "nc": true},
	{"id": "sparo", "testo": "Sparo nella stanza", "costo": 1},
	{"id": "raffica", "testo": "Raffica in un Corridoio", "costo": 1},
	{"id": "corpo", "testo": "Corpo a corpo", "costo": 1},
	{"id": "oggetto", "testo": "Usa un Oggetto", "costo": 1},
	{"id": "robot", "testo": "Attiva il Robot", "costo": 1},
	{"id": "scambio", "testo": "Scambia", "costo": 1, "nc": true},
	{"id": "tattico", "testo": "Usa l'Equipaggiamento tattico", "costo": 1},
	{"id": "stanza", "testo": "Usa la stanza", "costo": 2, "nc": true},
	{"id": "cauto", "testo": "Muoviti con cautela", "costo": 2},
	{"id": "passa", "testo": "Passa", "costo": 0},
]

func _init(dati: Dictionary) -> void:
	super(dati)

# =====================================================================
#  Ciclo principale
# =====================================================================

func gioca() -> void:
	await preparazione_iniziale()
	while not finita_partita:
		await fase_giocatori()
		if controlla_fine():
			break
		await fase_intrusi()
		if controlla_fine():
			break
		await fase_evento()
		if controlla_fine():
			break
		await fase_pulizia()
		if controlla_fine():
			break
	await chiudi_partita()

## draft dell'Equipaggiamento di supporto e scelta dei 4 segnalini della Cintura tattica
func preparazione_iniziale() -> void:
	fase = "preparazione"
	var offerta := []
	for k in 7:
		var o = pesca_da("supporto")
		if o != null:
			offerta.append(o)
	var ordine := range(pg.size())
	ordine.sort_custom(func(a, b): return pg[a].numero > pg[b].numero)
	for i in ordine:
		if pg[i].id == "contractor" or offerta.is_empty():
			continue
		var op := []
		for j in offerta.size():
			op.append({"id": j, "testo": offerta[j].nome + " - " + offerta[j].testo, "img": offerta[j].img})
		var k = await scegli_opzione(i, "Scegli il tuo Equipaggiamento di supporto", op)
		var o: Dictionary = offerta[int(k)]
		offerta.remove_at(int(k))
		await ottieni_oggetto(i, o)
	for i in ordine:
		for n in 4:
			var t = await scegli_opzione(i, "Cintura tattica: scegli il segnalino %d di 4" % (n + 1), [
				{"id": "M", "testo": "Munizioni"}, {"id": "O", "testo": "Ossigeno"}, {"id": "K", "testo": "Medikit"}, {"id": "G", "testo": "Granata"}])
			pg[i].cintura[n] = {"t": t, "v": 2} if t == "M" else {"t": t}
	cambiato.emit()

func fase_giocatori() -> void:
	fase = "giocatori"
	for p in pg:
		p.passato = p.stato != "attivo"
		p.azioni = 0
	rianima_coop()
	info("— Round %d: fase dei giocatori —" % round, "fase")
	var giri = 0
	while not finita_partita:
		var qualcuno = false
		for i in ordine_turno(true):
			var p: Dictionary = pg[i]
			if p.stato != "attivo" or p.passato:
				continue
			qualcuno = true
			await turno(i)
			if controlla_fine():
				return
		if not qualcuno:
			break
		giri += 1
		if giri > 60:
			break
	corrente = -1

func turno(i: int) -> void:
	var p: Dictionary = pg[i]
	corrente = i
	turno_di.emit(i)
	p.azioni = 0
	p.erase("_prove")
	p.adrenalina = false
	cambiato.emit()
	var limite = 2
	var sicurezza_giri = 0
	if ia != null:
		ia.vietate.erase(i)
	while p.stato == "attivo" and not p.passato and (p.azioni < limite or p.adrenalina) and not finita_partita:
		sicurezza_giri += 1
		if sicurezza_giri > 40:
			break
		var scelta = await scegli_azione(i)
		if scelta == null:
			continue
		var fatta: bool = await esegui(i, scelta)
		if neo():
			await neo_risolvi_pendenti()
		if fatta:
			p.azioni += 1
		elif p.ia and p.stato == "attivo":
			# l'IA non riprova la stessa scelta fallita in questo turno
			ia.vieta(i, scelta)
			if sicurezza_giri > 12:
				await passa(i)
		cambiato.emit()
		if p.stato != "attivo":
			break
	if p.stato == "attivo":
		await effetti_fine_turno(i)
	corrente = -1

func effetti_fine_turno(i: int) -> void:
	fine_turno(i)
	cambiato.emit()
	await pausa(0.2)

## l'azione scelta dal giocatore o dall'IA: {"tipo": "base", "id": ...} o {"tipo": "carta", "carta": indice}
## o {"tipo": "obiettivo", "k": 0/1}
func scegli_azione(i: int):
	var p: Dictionary = pg[i]
	var op = azioni_disponibili(i)
	if p.ia:
		var sc = await ia.scegli_azione(self, i, op)
		if ia.opz.get("debug", 0) == 2 and not has_meta("clone"):
			var nc = p.mano[sc.carta].get("id", "?") if sc is Dictionary and sc.get("tipo", "") == "carta" and sc.carta < p.mano.size() else ""
			info("   <IA %s: %s %s %s in combattimento=%s intrusi stanza=%d mun=%d>" % [p.nome, str(sc), nc, str(ia.piano.get(i, {})), in_combattimento(i), intrusi_in(p.pos).size(), ia._munizioni(self, p)])
		return sc
	in_attesa = true
	cambiato.emit()
	richiesta.emit(i, "azione", {"opzioni": op})
	var v = await risposta
	in_attesa = false
	return v

func costo(i: int, id: String) -> int:
	var p: Dictionary = pg[i]
	var c = 0
	for a in azioni_base:
		if a.id == id:
			c = a.costo
	if id == "muovi" and ha_ferita(p, "leg") and in_combattimento(i):
		c += 1
	if id == "cauto" and ha_ferita(p, "knee"):
		c += 1
	if id == "oggetto" and ha_ferita(p, "hand"):
		c += 1
	if id in ["sparo", "raffica"] and p.get("emicranie", false):
		c += 1
	if id == "robot" and robot.pos != p.pos:
		c += 1
	return c

## elenco delle azioni base con la loro disponibilità
func azioni_disponibili(i: int) -> Array:
	var p: Dictionary = pg[i]
	var carte = carte_pagabili(p).size()
	var l = []
	for a in azioni_base:
		var c = costo(i, a.id)
		var ok = carte >= c
		if a.get("nc", false) and in_combattimento(i):
			ok = false
		match a.id:
			"muovi", "cauto":
				ok = ok and corridoi_di(p.pos).any(func(k): return puo_attraversare(i, k))
			"sicurezza":
				ok = ok and not def_stanza(stanze[p.pos].def).get("no_sicurezza", false) and stanze[p.pos].sic < 3
			"sparo":
				ok = ok and not intrusi_in(p.pos).is_empty() and armi(p).any(func(x): return arma_a_distanza_pronta(p, x))
			"raffica":
				ok = ok and armi(p).any(func(x): return pronta_raffica(p, x)) and corridoi_di(p.pos).any(func(k): return not porta_chiusa(k))
			"corpo":
				ok = ok and not intrusi_in(p.pos).is_empty()
			"oggetto":
				ok = ok and tutti_oggetti(p).any(func(o): return oggetto_usabile(i, o))
			"robot":
				ok = ok and robot_attivabile(i) and (robot.pos == p.pos or ha_computer(p.pos) or p.dati)
				if p.dati and robot.pos != p.pos:
					c = 1
			"scambio":
				ok = ok and pg_in(p.pos).size() > 1
			"tattico":
				ok = ok and (p.cintura.any(func(g): return g != null) or (robot.pos == p.pos and robot.cintura.any(func(g): return g != null)) or tutti_oggetti(p).any(func(o): return not ("distanza" in o.tratti) and o.gettoni.any(func(g): return g != null)))
			"stanza":
				ok = ok and stanza_usabile(i, p.pos)
		if a.id == "sicurezza" and xyr and not xyriani_in(p.pos).is_empty():
			ok = false
		l.append({"id": a.id, "testo": a.testo, "costo": c, "ok": ok})
	l.append_array(azioni_xyr(i))
	l.append_array(azioni_sang(i))
	return l

func esegui(i: int, scelta) -> bool:
	var p: Dictionary = pg[i]
	if scelta is Dictionary and scelta.get("tipo", "") == "carta":
		var j: int = scelta.carta
		if j < 0 or j >= p.mano.size():
			return false
		var c: Dictionary = p.mano[j]
		if not carta_giocabile(i, c):
			info("Questa carta ora non si può giocare.")
			return false
		if await reazione_controllo(i):
			p.mano.erase(c)
			p.scarti.append(c)
			return true
		return await gioca_carta(i, c)
	if scelta is Dictionary and scelta.get("tipo", "") == "obiettivo":
		await scegli_obiettivo(i, scelta.k)
		return false
	var id: String = scelta.id if scelta is Dictionary else str(scelta)
	if id == "passa":
		await passa(i)
		return true
	if id.begins_with("xyr_"):
		return await esegui_xyr(i, id)
	if id.begins_with("sang_"):
		return await esegui_sang(i, id)
	var c = costo(i, id)
	if id == "robot" and p.dati and robot.pos != p.pos:
		c = 1
	if carte_pagabili(p).size() < c:
		return false
	if await reazione_controllo(i):
		await paga(i, c)
		return true
	# si sceglie prima cosa fare, poi si paga
	var ok = false
	match id:
		"muovi":
			var lst = op_corridoi(p.pos, func(k): return puo_attraversare(i, k))
			var k = await scegli_opzione(i, "Attraverso quale Corridoio ti muovi?", lst, true)
			if k == null or not await paga(i, c):
				return false
			await muovi(i, k)
			ok = true
		"cauto":
			var lst = op_corridoi(p.pos, func(k): return puo_attraversare(i, k))
			var k = await scegli_opzione(i, "Muoviti con cautela: quale Corridoio?", lst, true)
			if k == null or not await paga(i, c):
				return false
			await muovi(i, k, {"cauto": true})
			ok = true
		"sicurezza":
			if not await paga(i, c):
				return false
			metti_sicurezza(p.pos, 1)
			ok = true
		"sparo":
			if not await paga(i, c):
				return false
			ok = await azione_sparo(i)
		"raffica":
			if not await paga(i, c):
				return false
			ok = await azione_raffica(i)
		"corpo":
			if not await paga(i, c):
				return false
			ok = await azione_corpo(i)
		"oggetto":
			var lst = tutti_oggetti(p).filter(func(o): return oggetto_usabile(i, o))
			var op = []
			for o in lst:
				op.append({"id": lst.find(o), "testo": o.nome + " - " + o.testo, "img": o.img})
			var k = await scegli_opzione(i, "Quale Oggetto usi?", op, true)
			if k == null or not await paga(i, c):
				return false
			ok = await usa_oggetto(i, lst[int(k)])
		"robot":
			if not await paga(i, c):
				return false
			ok = await attiva_robot(i)
		"scambio":
			if not await paga(i, c):
				return false
			ok = await scambio(i)
		"tattico":
			if not await paga(i, c):
				return false
			ok = await usa_tattico(i)
		"stanza":
			if not await paga(i, c):
				return false
			ok = await usa_stanza(i)
	return true

func passa(i: int) -> void:
	var p: Dictionary = pg[i]
	if p.armatura != null and p.armatura.id == "nbc_suit" and not p.armatura.guasto:
		guadagna_ossigeno(i, 1)
		info("La tuta NBC dà 1 Ossigeno a %s." % p.nome)
	# si possono scartare carte (anche Contaminazione) passando
	var libere: Array = range(p.mano.size()).filter(func(j): return not p.mano[j].get("inf", false))
	if not libere.is_empty():
		var scelte = await chiedi(i, "carte", {"testo": "Passi: scegli le carte da scartare" + ("." if sang() else " (anche Contaminazioni)."), "n": libere.size(), "min": 0, "filtro": libere, "passa": true})
		if scelte != null and not scelte.is_empty():
			var lst: Array = scelte.duplicate()
			lst.sort()
			lst.reverse()
			for j in lst:
				p.scarti.append(p.mano[j])
				p.mano.remove_at(j)
	if sang():
		await passa_sang(i)
	p.passato = true
	info("%s passa." % p.nome)
	await passa_xyr(i)
	if ha_ferita(p, "guts"):
		aggiungi_contaminazione(i, 1)
	if ha_ferita(p, "bleeding"):
		perdi_salute(i, 1)
	if ha_ferita(p, "lungs"):
		if p.oss <= 0:
			perdi_salute(i, 2)
		else:
			perdi_ossigeno(i, 1)

func scegli_obiettivo(i: int, k: int) -> void:
	var p: Dictionary = pg[i]
	if p.scelto >= 0 or p.obiettivi.size() < 2:
		return
	p.scelto = k
	var n: int = PESCA_OBIETTIVO[mini(obiettivo_track, 4)]
	obiettivo_track = mini(obiettivo_track + 1, 4)
	pesca(i, n)
	info("%s sceglie il suo Obiettivo e pesca %d carte." % [p.nome, n])

func usa_tattico(i: int) -> bool:
	var p: Dictionary = pg[i]
	var fonti = []
	for j in 4:
		if p.cintura[j] != null:
			fonti.append({"lista": p.cintura, "j": j, "dove": "Cintura"})
	for o in tutti_oggetti(p):
		if "distanza" in o.tratti:
			continue
		for j in o.gettoni.size():
			if o.gettoni[j] != null:
				fonti.append({"lista": o.gettoni, "j": j, "dove": o.nome})
	if robot.pos == p.pos:
		for j in robot.cintura.size():
			if robot.cintura[j] != null:
				fonti.append({"lista": robot.cintura, "j": j, "dove": "Robot"})
	var usato = false
	while true:
		var op = [{"id": -1, "testo": "Basta così"}]
		for f in fonti:
			var g = f.lista[f.j]
			if g == null:
				continue
			op.append({"id": fonti.find(f), "testo": "%s (%s)" % [nome_gettone(g), f.dove]})
		if op.size() == 1:
			break
		var k = await scegli_opzione(i, "Quale segnalino usi?", op)
		if k == null or int(k) < 0:
			break
		var f = fonti[int(k)]
		var g = f.lista[f.j]
		match g.t:
			"M":
				var arm = armi(p).filter(func(a): return "distanza" in a.tratti and a.gettoni.any(func(x): return x == null))
				if arm.is_empty():
					info("Nessuna Arma da ricaricare.")
					continue
				var a = arm[0]
				if arm.size() > 1:
					var opa = []
					for x in arm:
						opa.append({"id": arm.find(x), "testo": x.nome})
					a = arm[int(await scegli_opzione(i, "Quale Arma ricarichi?", opa))]
				for j in a.gettoni.size():
					if a.gettoni[j] == null and a.slot[j] in ["M", "Q"]:
						a.gettoni[j] = g
						break
				info("%s ricarica %s." % [p.nome, a.nome])
			"O":
				guadagna_ossigeno(i, 3)
				info("%s usa una bombola: +3 Ossigeno." % p.nome)
			"K":
				recupera_salute(i, 2)
			"G":
				var opk = op_corridoi(p.pos, func(kk): return not porta_chiusa(kk))
				if opk.is_empty():
					continue
				await granata(i, await scegli_opzione(i, "In quale Corridoio lanci la Granata?", opk))
		f.lista[f.j] = null
		usato = true
		if p.stato != "attivo":
			break
	return usato

func nome_gettone(g: Dictionary) -> String:
	match g.t:
		"M":
			return "Munizioni" + (" (mezzo)" if g.get("v", 2) == 1 else "")
		"O":
			return "Ossigeno"
		"G":
			return "Granata"
		"K":
			return "Medikit"
	return g.t

func scambio(i: int) -> bool:
	var p: Dictionary = pg[i]
	var altri = pg_in(p.pos).filter(func(j): return j != i)
	var opp = []
	for j in altri:
		opp.append({"id": j, "testo": pg[j].nome})
	var j = await scegli_opzione(i, "Con chi scambi?", opp, true)
	if j == null:
		return false
	j = int(j)
	var op = []
	for o in p.zaino + p.mani.filter(func(x): return x != null):
		op.append({"id": "d" + str(op.size()), "testo": "Dai " + o.nome, "ogg": o})
	for o in pg[j].zaino + pg[j].mani.filter(func(x): return x != null):
		op.append({"id": "r" + str(op.size()), "testo": "Chiedi " + o.nome, "ogg": o})
	if op.is_empty():
		return false
	var c = await scegli_opzione(i, "Cosa scambiate?", op, true)
	if c == null:
		return false
	var voce: Dictionary = {}
	for v in op:
		if v.id == c:
			voce = v
	var o: Dictionary = voce.ogg
	if str(c).begins_with("d"):
		scarta_da(p, o)
		await ottieni_oggetto(j, o)
	else:
		if not await si_no(j, "%s ti chiede %s: accetti?" % [p.nome, o.nome]):
			info("%s rifiuta lo scambio." % pg[j].nome)
			return true
		scarta_da(pg[j], o)
		await ottieni_oggetto(i, o)
	return true

func scarta_da(p: Dictionary, o: Dictionary) -> void:
	for h in 2:
		if p.mani[h] == o:
			p.mani[h] = null
	p.zaino.erase(o)

# =====================================================================
#  Fasi degli Intrusi, Evento, Pulizia
# =====================================================================

func fase_intrusi() -> void:
	fase = "intrusi"
	info("— Fase degli Intrusi —", "fase")
	# incendi (i Neoflesh non temono il semplice fuoco: questo passo si salta)
	for s in stanze:
		if neo():
			break
		if not stanze[s].fuoco:
			continue
		for x in intrusi_in(s).duplicate():
			if x.t == "larva":
				rimuovi_intruso(x, "brucia")
			elif x.t == "regina":
				await colpi_regina(1, false, -1)
			else:
				x.colpi += 1
		if stanze[s].def == "nest" and uova > 0:
			uova -= 1
			info("Un Uovo brucia nel Nido.")
			if uova <= 0:
				nido_distrutto = true
	# attacchi
	for s in ordina_stanze(stanze.keys()):
		var lst = intrusi_in(s)
		lst.sort_custom(func(a, b): return GRANDEZZA[a.t] > GRANDEZZA[b.t])
		for x in lst:
			var pres = pg_in(s)
			if pres.is_empty() or not intrusi.has(x):
				break
			await attacco(x, pres[0])
			await pausa(0.2)
	if neo():
		await neo_risolvi_pendenti()
		await attiva_guizzanti()
	cambiato.emit()

func fase_evento() -> void:
	fase = "evento"
	info("— Fase Evento —", "fase")
	# decisione di partenza del Lander
	var a_bordo = pg.filter(func(p): return p.stato == "lander")
	if not a_bordo.is_empty():
		var parte = false
		for p in a_bordo:
			if await si_no(p.i, "Sei sul Lander: decolli adesso?"):
				parte = true
				break
		if parte:
			lander = "partito"
			for p in a_bordo:
				p.stato = "fuggito"
				p.fuga = "lander"
				uova_fuori += p.uova
				if p.dati:
					dati_fuori += 1
					dati_fuori_lander += 1
				p.contam_fuori = conta_contaminazioni(p)
				info("%s fugge con il Lander!" % p.nome, "fuga")
	if controlla_fine():
		return
	await fase_xyr()
	if controlla_fine():
		return
	var c = pesca_da("eventi")
	while c != null and c.get("xyr", false):
		await evento_xyr(c)
		c = pesca_da("eventi")
	if c != null:
		await evento(c)
		if c.es == "rimescola_carta":
			mazzi.eventi.append(c)
			mescola(mazzi.eventi)
		elif c.es == "rimescola_eventi":
			mazzi.eventi.append(c)
			mescola(mazzi.eventi)
		else:
			scarti.eventi.append(c)
	if controlla_fine():
		return
	await sviluppo_sacca()

func sviluppo_sacca() -> void:
	if neo():
		await sviluppo_neo()
		return
	if sang():
		await sviluppo_sang()
		return
	var t = await pesca_sacca_xyr()
	if t.is_empty():
		return
	var nome: String = {"vuoto": "vuoto", "larva": "Larva", "adulto": "Adulto", "drone": "Drone", "regina": "Regina"}[t.t]
	match t.t:
		"vuoto":
			aggiungi_in_sacca("adulto")
			aggiungi_in_sacca("adulto")
			info("Sviluppo della colonia: segnalino vuoto, 2 Adulti in più nella sacca.", "intruso")
		"larva":
			aggiungi_in_sacca("drone")
			aggiungi_in_sacca("drone")
			info("Sviluppo della colonia: Larva, 2 Droni in più nella sacca.", "intruso")
		"adulto", "drone":
			if regina_viva:
				aggiungi_in_sacca("regina")
				aggiungi_in_sacca("regina")
				info("Sviluppo della colonia: %s, 2 segnalini Regina in più nella sacca." % nome, "intruso")
			else:
				aggiungi_in_sacca("larva")
				aggiungi_in_sacca("larva")
				info("Sviluppo della colonia: %s, 2 Larve in più nella sacca." % nome, "intruso")
		"regina":
			if regina_viva:
				if not regina_in_gioco().is_empty():
					info("Sviluppo della colonia: la Regina si attiva!", "intruso")
					await attiva_regina()
				else:
					aggiungi_in_sacca("larva")
					aggiungi_in_sacca("larva")
					info("Sviluppo della colonia: Regina, 2 Larve in più nella sacca.", "intruso")
			else:
				info("Sviluppo della colonia: segnalino Regina, ma la Regina è morta.", "intruso")
	restituisci(t)

func fase_pulizia() -> void:
	fase = "pulizia"
	primo = (primo + 1) % pg.size()
	if sang():
		await fine_round_sang()
	for p in pg:
		if p.stato in ["attivo", "lander"]:
			var manca: int = dimensione_mano(p) - p.mano.size()
			if manca > 0:
				pesca(p.i, manca)
	if round >= ULTIMO_ROUND:
		info("Il tempo è scaduto: chi è ancora nella Struttura è perduto.", "morte")
		for p in pg:
			if p.stato in ["attivo", "lander"]:
				p.stato = "morto"
		finita_partita = true
		return
	round += 1
	info("Inizia il round %d." % round, "fase")
	controlla_corpi()
	if auto_round >= 0 and round >= auto_round:
		info("AUTODISTRUZIONE! La Struttura esplode.", "morte")
		distruggi_struttura()
		return
	if lander == "volo" and round >= lander_round:
		if aa_rimossi or not aa[0]:
			lander = "atterrato"
			aa_rimossi = true
			info("Il Lander atterra nella Zona d'atterraggio!", "fuga")
		else:
			lander = "distrutto"
			if OS.has_environment("DIAG_OSS"):
				var lb = stanze.keys().filter(func(k): return stanze[k].def == "lsc_b")
				print("DIAG abbattuto R%d lscb=%s visto=%s stanze=%d" % [round, ("guasto" if stanze[lb[0]].guasto else "ok") if not lb.is_empty() else "no", str(aa_visto), stanze.size()])
			info("La contraerea abbatte il Lander!", "morte")
	cambiato.emit()

func rianima_coop() -> void:
	if modo != "coop":
		return
	for p in pg:
		if p.stato == "morto" and p.has("corpo") and stanze.has(p.corpo) and stanze[p.corpo].def == "surgery" and intrusi_in(p.corpo).is_empty() and not stanze[p.corpo].guasto:
			p.stato = "attivo"
			p.pos = p.corpo
			p.ferite = []
			p.salute = 3
			info("L'AutoDoc rianima %s!" % p.nome, "fuga")

func muori(i: int, perche := "") -> void:
	var dove: String = pg[i].pos
	super(i, perche)
	if modo == "coop":
		pg[i].corpo = dove

func chiudi_partita() -> void:
	fase = "fine"
	if auto_round >= 0 and not distrutta and round >= ULTIMO_ROUND and auto_round > ULTIMO_ROUND:
		distruggi_struttura()
	calcola_esito()
	cambiato.emit()
	finita.emit(esito)

# =====================================================================
#  Simulazione per la pianificazione dell'IA (su una copia della partita)
# =====================================================================

## copia indipendente della partita: tutti i personaggi decisi dall'IA, niente pause
func clona(seme := -1) -> Gioco:
	var c = Gioco.new(D)
	for pr in get_property_list():
		if not (pr.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var n: String = pr.name
		if n in ["ia", "eff", "D", "rng", "diario"]:
			continue
		var v = get(n)
		if v is Dictionary or v is Array:
			c.set(n, v.duplicate(true))
		else:
			c.set(n, v)
	c.eff = c
	c.rng = RandomNumberGenerator.new()
	if seme >= 0:
		c.rng.seed = seme
	else:
		c.rng.randomize()
	c.veloce = true
	c.diario = []
	# le informazioni nascoste non si conoscono: le simulazioni rimescolano mazzi, pile e Antiaereo
	for m in ["eventi", "attacchi", "esplorazione", "regina", "ferite", "contaminazione", "ogg_G", "ogg_R", "ogg_V"]:
		if c.mazzi.has(m):
			c.mescola_rng(c.mazzi[m])
	for t in c.pile_stanze:
		c.mescola_rng(c.pile_stanze[t])
	c.mescola_rng(c.pila_corridoi)
	for q in c.pg:
		c.mescola_rng(q.mazzo)
	if not c.aa_visto and not c.aa_rimossi and c.aa.size() == 2 and c.rng.randf() < 0.5:
		c.aa.reverse()
	for p in c.pg:
		p.ia = true
		p.remoto = false
	return c

func mescola_rng(a: Array) -> void:
	for k in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = a[k]
		a[k] = a[j]
		a[j] = t

## dopo un'azione di i: finisce il suo turno, il resto della fase dei giocatori, il round e quello successivo
func simula_orizzonte(i: int, fatta: bool, round_extra := 1) -> void:
	var p: Dictionary = pg[i]
	if fatta:
		p.azioni += 1
	var giri = 0
	while p.stato == "attivo" and not p.passato and (p.azioni < 2 or p.adrenalina) and not finita_partita and giri < 8:
		giri += 1
		var scelta = await scegli_azione(i)
		if scelta == null:
			continue
		if await esegui(i, scelta):
			p.azioni += 1
		elif p.stato == "attivo":
			ia.vieta(i, scelta)
		if neo():
			await neo_risolvi_pendenti()
	if p.stato == "attivo" and not finita_partita:
		await effetti_fine_turno(i)
	corrente = -1
	if controlla_fine():
		return
	# gli altri giocatori di questa fase
	var ordine: Array = ordine_turno(true)
	var dopo: Array = ordine.slice(ordine.find(i) + 1) if ordine.has(i) else ordine
	for j in dopo:
		if pg[j].stato == "attivo" and not pg[j].passato:
			await turno(j)
			if controlla_fine():
				return
	var g2 = 0
	while not finita_partita and g2 < 30:
		g2 += 1
		var qualcuno = false
		for j in ordine_turno(true):
			if pg[j].stato != "attivo" or pg[j].passato:
				continue
			qualcuno = true
			await turno(j)
			if controlla_fine():
				return
		if not qualcuno:
			break
	corrente = -1
	for k in round_extra + 1:
		if k > 0:
			await fase_giocatori()
			if controlla_fine():
				return
		await fase_intrusi()
		if controlla_fine():
			return
		await fase_evento()
		if controlla_fine():
			return
		await fase_pulizia()
		if controlla_fine():
			return
