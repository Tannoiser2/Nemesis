class_name Effetti
extends Xyriani
## Effetti di carte Azione, Oggetti, Stanze, Eventi, Robot e condizioni di vittoria.

func _init(dati: Dictionary) -> void:
	super(dati)
	eff = self

# =====================================================================
#  Aiuti per le scelte
# =====================================================================

func op_corridoi(s: String, filtro := Callable()) -> Array:
	var op = []
	for k in ordina_corridoi(corridoi_di(s)):
		if filtro.is_valid() and not filtro.call(k):
			continue
		var o = altro_capo(k, s)
		var t = "Corridoio verso " + (nome_stanza(o) if stanze.has(o) else "zona inesplorata") + Mappa.dove(s, o)
		var n = intrusi_corr(k).size()
		if n > 0:
			t += " (%d Intrusi)" % n
		op.append({"id": k, "testo": t, "corr": k})
	return op

func op_intrusi_stanza(s: String) -> Array:
	var op = []
	for x in intrusi_in(s):
		op.append({"id": x.id, "testo": "%s (%d Colpi)" % [nome_x(x), x.colpi], "stanza": s})
	return op

func intruso_da_id(id) -> Dictionary:
	for x in intrusi:
		if x.id == int(id):
			return x
	return {}

func op_stanze(filtro: Callable) -> Array:
	var op = []
	for s in ordina_stanze(stanze.keys()):
		if not stanza_scoperta(s):
			continue
		if filtro.call(s):
			op.append({"id": s, "testo": nome_stanza(s), "stanza": s})
	return op

func porte_accessibili(s: String, chiuse := true, aperte := true) -> Array:
	var l = []
	for k in corridoi_di(s):
		var c: Dictionary = corridoi[k]
		if not c.porta_slot or c.porta == "distrutta":
			continue
		# una porta è accessibile se si trova in un corridoio adiacente, senza altre porte chiuse in mezzo
		if c.porta == "chiusa" and chiuse:
			l.append(k)
		elif c.porta == "" and aperte:
			l.append(k)
	return l

func tutte_porte(chiuse := true, aperte := true) -> Array:
	var l = []
	for k in corridoi:
		var c: Dictionary = corridoi[k]
		if not c.porta_slot or c.porta == "distrutta":
			continue
		if (c.porta == "chiusa" and chiuse) or (c.porta == "" and aperte):
			l.append(k)
	return ordina_corridoi(l)

func apri_chiudi(i: int, lst: Array) -> bool:
	if lst.is_empty():
		info("Nessuna Porta disponibile.")
		return false
	var op = []
	for k in lst:
		op.append({"id": k, "testo": ("Apri" if corridoi[k].porta == "chiusa" else "Chiudi") + " la Porta del Corridoio %d" % corridoi[k].id, "corr": k})
	var k = await scegli_opzione(i, "Quale Porta?", op)
	if k == null:
		return false
	if corridoi[k].porta == "chiusa":
		corridoi[k].porta = ""
		info("%s apre una Porta." % pg[i].nome)
	else:
		corridoi[k].porta = "chiusa"
		info("%s chiude una Porta." % pg[i].nome)
	return true

func distruggi_porta(i: int) -> bool:
	var lst = porte_accessibili(pg[i].pos, true, false)
	if lst.is_empty():
		info("Nessuna Porta chiusa accessibile.")
		return false
	var op = []
	for k in lst:
		op.append({"id": k, "testo": "Distruggi la Porta del Corridoio %d" % corridoi[k].id, "corr": k})
	var k = await scegli_opzione(i, "Quale Porta distruggi?", op)
	if k == null:
		return false
	corridoi[k].porta = "distrutta"
	info("%s distrugge una Porta." % pg[i].nome)
	return true

func metti_sicurezza(s: String, n: int) -> void:
	if not stanze.has(s) or def_stanza(stanze[s].def).get("no_sicurezza", false) or not intrusi_in(s).is_empty():
		info("Non si può mettere in sicurezza questa stanza.")
		return
	stanze[s].sic = mini(3, stanze[s].sic + n)
	info("%s: segnalini Sicurezza %d." % [nome_stanza(s), stanze[s].sic])

func rinforza(i: int, filtro: Callable) -> bool:
	var op = []
	for k in ordina_corridoi(corridoi.keys()):
		var c: Dictionary = corridoi[k]
		if c.rinf or c.hib or not intrusi_corr(k).is_empty():
			continue
		if filtro.call(k):
			op.append({"id": k, "testo": "Rinforza il Corridoio %d" % c.id, "corr": k})
	if op.is_empty():
		info("Nessun Corridoio da rinforzare.")
		return false
	var k = await scegli_opzione(i, "Quale Corridoio rinforzi?", op)
	if k == null:
		return false
	corridoi[k].rinf = true
	corridoi[k].seg = false
	corridoi[k].ombre = 0
	info("%s rinforza un Corridoio." % pg[i].nome)
	return true

func corr_verso_pg_o_robot(k: String) -> bool:
	for s in Mappa.estremi(k):
		if s == robot.pos or not pg_in(s).is_empty():
			return true
	return false

func scarta_guasto_qui(i: int) -> bool:
	var p: Dictionary = pg[i]
	var op = []
	if stanze[p.pos].guasto:
		op.append({"id": "stanza", "testo": "Malfunzionamento della stanza"})
	for o in tutti_oggetti(p):
		if o.guasto:
			op.append({"id": "o" + str(tutti_oggetti(p).find(o)), "testo": "Malfunzionamento su " + o.nome})
	if robot.guasto and robot.pos == p.pos:
		op.append({"id": "robot", "testo": "Malfunzionamento del Robot"})
	if op.is_empty():
		info("Nessun Malfunzionamento da scartare qui.")
		return false
	var c = await scegli_opzione(i, "Quale Malfunzionamento scarti?", op)
	if c == null:
		return false
	if c == "stanza":
		stanze[p.pos].guasto = false
	elif c == "robot":
		robot.guasto = false
	else:
		tutti_oggetti(p)[int(str(c).substr(1))].guasto = false
	info("%s ripara un Malfunzionamento." % p.nome)
	return true

func cerca(i: int, mazzi_scelti: String, tieni := 1) -> void:
	var p: Dictionary = pg[i]
	var pescati = []
	for m in mazzi_scelti:
		var o = pesca_da("ogg_" + m)
		if o != null:
			pescati.append(o)
	if pescati.is_empty():
		info("Non c'è niente da trovare.")
		return
	for t in tieni:
		if pescati.is_empty():
			break
		var op = []
		for j in pescati.size():
			op.append({"id": j, "testo": pescati[j].nome + " - " + pescati[j].testo, "img": pescati[j].img})
		var k = await scegli_opzione(i, "Quale Oggetto tieni?", op)
		var o = pescati[int(k)]
		pescati.remove_at(int(k))
		await ottieni_oggetto(i, o)
	for o in pescati:
		mazzi["ogg_" + o.mazzo].append(o)

func comando(i: int, qualsiasi := false) -> Array:
	## personaggi a cui si può dare un Comando (grado inferiore, nella stanza o vicina)
	var p: Dictionary = pg[i]
	var l = []
	var zone = [p.pos] + stanze_vicine(p.pos)
	for j in ordine_turno():
		if j == i:
			continue
		if pg[j].rango >= p.rango:
			continue
		if qualsiasi or pg[j].pos in zone:
			l.append(j)
	return l

func reazione_comando(j: int) -> bool:
	## il personaggio j può annullare un Comando con la reazione di Catena di comando
	var p: Dictionary = pg[j]
	for c in p.mano:
		if c.k == "azione" and c.get("reazione", "") in ["cancella_comando", "ignora_comando"]:
			if await si_no(j, "Ti stanno dando un Comando: giochi la reazione di %s per annullarlo?" % c.nome):
				p.mano.erase(c)
				p.scarti.append(c)
				info("%s annulla il Comando." % p.nome)
				return true
	return false

# =====================================================================
#  Prevenire gli attacchi (oggetti e reazioni)
# =====================================================================

func prevenire_attacco(x: Dictionary, i: int) -> bool:
	var p: Dictionary = pg[i]
	var op = []
	for o in tutti_oggetti(p):
		if o.id == "assault_shotgun" and not o.guasto and munizioni_arma(p, o) > 0:
			op.append({"id": "pompa", "testo": "Fucile a pompa: spendi tutte le Munizioni, 1 Colpo e niente attacco"})
		if o.id == "bayonet" and not o.guasto:
			op.append({"id": "baionetta", "testo": "Baionetta: metti un Malfunzionamento e previeni l'attacco"})
	for c in p.mano:
		if c.k == "azione" and c.get("reazione", "") == "devia_attacco" and pg_in(p.pos).size() > 1:
			op.append({"id": "devia", "testo": "Al riparo (reazione): l'Intruso attacca un altro personaggio"})
	if corrente == i:
		for c in p.mano:
			if c.k == "azione" and c.get("reazione", "") == "previeni_turno":
				if await si_no(i, "Nervi d'acciaio (reazione): previeni l'attacco del %s?" % nome_x(x)):
					p.mano.erase(c)
					p.scarti.append(c)
					info("%s non batte ciglio." % p.nome)
					return true
				break
	if not uav.is_empty() and uav.pos == p.pos and uav.pg < pg.size() and pg[uav.pg].stato == "attivo":
		var op_uav = pg[uav.pg]
		for c in op_uav.mano:
			if c.k == "azione" and c.get("reazione", "") == "difesa_uav":
				if await si_no(op_uav.i, "Sistemi di difesa (reazione): l'UAV protegge %s dall'attacco?" % p.nome):
					op_uav.mano.erase(c)
					op_uav.scarti.append(c)
					info("L'UAV intercetta l'attacco a %s." % p.nome)
					return true
				break
	var ufficiale = -1
	for j in pg_in(p.pos):
		for c in pg[j].mano:
			if c.k == "azione" and c.get("reazione", "") == "ignora_attacco":
				ufficiale = j
	if op.is_empty() and ufficiale < 0:
		return false
	if not op.is_empty():
		op.push_front({"id": "no", "testo": "Subisci l'attacco"})
		var c = await scegli_opzione(i, "Un %s ti attacca!" % nome_x(x), op)
		match str(c):
			"pompa":
				for o in tutti_oggetti(p):
					if o.id == "assault_shotgun":
						while munizioni_arma(p, o) > 0:
							spendi_munizioni(p, o)
				await infliggi(x, 1, i)
				info("%s ferma l'Intruso con il fucile a pompa." % p.nome)
				return true
			"baionetta":
				for o in tutti_oggetti(p):
					if o.id == "bayonet":
						await guasta_oggetto(i, o)
				info("%s para con la baionetta." % p.nome)
				return true
			"devia":
				for c2 in p.mano:
					if c2.get("reazione", "") == "devia_attacco":
						p.mano.erase(c2)
						p.scarti.append(c2)
						break
				var altri = pg_in(p.pos).filter(func(j): return j != i)
				var opp = []
				for j in altri:
					opp.append({"id": j, "testo": pg[j].nome})
				var j = await scegli_opzione(i, "Chi viene attaccato al tuo posto?", opp)
				await attacco(x, int(j))
				return true
	if ufficiale >= 0:
		if await si_no(ufficiale, "Mantenete la calma (reazione): annulli l'attacco a %s?" % p.nome):
			for c in pg[ufficiale].mano:
				if c.get("reazione", "") == "ignora_attacco":
					pg[ufficiale].mano.erase(c)
					pg[ufficiale].scarti.append(c)
					break
			info("%s mantiene la calma: attacco annullato." % pg[ufficiale].nome)
			return true
	return false

# =====================================================================
#  Effetti speciali delle armi
# =====================================================================

func effetto_arma(i: int, a: Dictionary, quale: String, s: String) -> void:
	var p: Dictionary = pg[i]
	match a.id:
		"gatling", "bf_gun":
			if quale == "speciale":
				await guasta_oggetto(i, a)
				info("%s si inceppa." % a.nome)
		"smg":
			if quale == "proiettili":
				var op = op_intrusi_stanza(p.pos)
				if not op.is_empty():
					var x = intruso_da_id(await scegli_opzione(i, "Mitraglietta: a chi infliggi 1 Colpo?", op))
					await infliggi(x, 1, i)
		"plasma_gun":
			perdi_salute(i, 2 * a.segnalini)
			a.segnalini += 1
			info("Il fucile al plasma si surriscalda.")
		"sonic_gun":
			metti_guasto(s)
		"flamethrower":
			metti_fuoco(s)

func effetto_salute_regina(c: Dictionary, i: int) -> void:
	if sang() and str(c.eff).begins_with("s_"):
		await effetto_re(c, i)
		return
	var q = regina_in_gioco()
	match c.eff:
		"respingi":
			if not q.is_empty():
				await respingi(q, i)
		"riserva":
			if not q.is_empty():
				intrusi.erase(q)
				info("La Regina fugge nell'oscurità.")
		"attiva":
			await attiva_regina(i)
		"regine_sacca":
			while not pile.regina.is_empty():
				aggiungi_in_sacca("regina")
		"pesca2":
			if not q.is_empty() and q.st != "":
				for j in pg_in(q.st):
					pesca(j, 2)
		"rumore":
			if not q.is_empty() and q.st != "":
				for j in pg_in(q.st):
					await tiro_rumore(j)
		"guasto":
			if not q.is_empty():
				if q.st != "":
					metti_guasto(q.st)
				elif corridoi[q.co].rinf:
					corridoi[q.co].rinf = false

# =====================================================================
#  Oggetti
# =====================================================================

func oggetto_usabile(i: int, o: Dictionary) -> bool:
	if not o.get("usa", false) or o.guasto:
		return false
	if o.get("nc", false) and in_combattimento(i):
		return false
	var p: Dictionary = pg[i]
	match o.id:
		"aa_codes", "log_codes", "els_codes", "contamination_codes":
			return ha_computer(p.pos) and not stanze[p.pos].guasto
		"portable_device":
			return ha_computer(p.pos) or stanze[p.pos].def.begins_with("lsc")
		"six_shooter_cartridge":
			return armi(p).any(func(a): return a.id == "old_six_shooter" and int(a.get("proiettili", 0)) < 6)
		"orbital_maneuvering":
			return lander == "volo" and lander_round - round <= 3 and not stanze_vicine(p.pos).is_empty()
		"plasma_torch":
			return not corridoi_di(p.pos).filter(func(k): return not porta_chiusa(k)).is_empty()
		"cheat_codes":
			return ha_computer(p.pos)
		"karcher":
			return stanze[p.pos].fuoco or not intrusi_in(p.pos).is_empty()
	return true

func usa_oggetto(i: int, o: Dictionary) -> bool:
	var p: Dictionary = pg[i]
	var fatto = true
	match o.id:
		"six_shooter_cartridge":
			for a in armi(p):
				if a.id == "old_six_shooter":
					a.proiettili = 6
			info("La Vecchia sei colpi torna a 6 Proiettili.")
		"orbital_maneuvering":
			var z = await scegli_opzione(i, "Sistema di manovra orbitale: dove fai atterrare il Lander?", op_stanze(func(q): return q in stanze_vicine(p.pos)), true)
			if z == null:
				return false
			lander = "atterrato"
			lander_stanza = z
			info("Il Lander atterra in %s!" % nome_stanza(z), "fuga")
			for x in intrusi_in(z):
				await respingi(x, i)
			for j in pg_in(z):
				perdi_salute(j, 2)
		"plasma_torch":
			var op = op_corridoi(p.pos, func(k): return not porta_chiusa(k))
			var k = await scegli_opzione(i, "Torcia al plasma: quale passaggio chiudi?", op, true)
			if k == null:
				return false
			corridoi[k].porta_slot = true
			corridoi[k].porta_lato = p.pos
			corridoi[k].porta = "chiusa"
			info("%s salda una Porta." % p.nome)
		"cheat_codes":
			var opz = []
			for z in stanze:
				if stanze[z].def.begins_with("lsc") and not supporto_rimosso:
					opz.append({"id": z, "testo": "Usa " + nome_stanza(z)})
			opz.append({"id": "porte", "testo": "Apri e/o chiudi quante Porte vuoi"})
			var sc = await scegli_opzione(i, "Codici trucco:", opz, true)
			if sc == null:
				return false
			if sc == "porte":
				while true:
					var op = []
					for k in ordina_corridoi(corridoi.keys()):
						if corridoi[k].porta_slot and corridoi[k].porta != "distrutta":
							op.append({"id": k, "testo": ("Apri" if corridoi[k].porta == "chiusa" else "Chiudi") + " la Porta %s - %s" % [nome_estremo(Mappa.estremi(k)[0]), nome_estremo(Mappa.estremi(k)[1])], "corr": k})
					op.append({"id": "basta", "testo": "Basta così"})
					var k = await scegli_opzione(i, "Quale Porta?", op)
					if k == null or k == "basta":
						break
					corridoi[k].porta = "aperta" if corridoi[k].porta == "chiusa" else "chiusa"
			else:
				var prima: String = p.pos
				p.pos = sc
				await usa_stanza(i, true)
				if p.pos == sc:
					p.pos = prima
		"karcher":
			var opz = []
			if stanze[p.pos].fuoco:
				opz.append({"id": "f", "testo": "Scarta l'Incendio"})
			if not intrusi_in(p.pos).is_empty():
				opz.append({"id": "r", "testo": "Respingi 1 Intruso"})
			var sc = await scegli_opzione(i, "Idropulitrice:", opz, true)
			if sc == "f":
				stanze[p.pos].fuoco = false
			elif sc == "r":
				await respingi(intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op_intrusi_stanza(p.pos))), i)
			else:
				return false
			o.guasto = true
		"fire_extinguisher":
			var c = await scegli_opzione(i, "Estintore:", [{"id": "fuoco", "testo": "Scarta l'Incendio della stanza"}, {"id": "respingi", "testo": "Respingi 1 Intruso"}], true)
			if c == "fuoco":
				stanze[p.pos].fuoco = false
			elif c == "respingi":
				var op = op_intrusi_stanza(p.pos)
				if op.is_empty():
					return false
				await respingi(intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op)), i)
			else:
				return false
		"robot_controller", "robot_controller_s":
			if o.id == "robot_controller_s" and await si_no(i, "Portare il Robot nella tua stanza (invece di attivarlo)?"):
				robot.pos = p.pos
				robot.rivelato = true
				info("Il Robot raggiunge %s." % p.nome)
				return true
			fatto = await attiva_robot(i)
			return fatto
		"tools":
			var c = await scegli_opzione(i, "Attrezzi:", [{"id": "g", "testo": "Scarta un Malfunzionamento"}, {"id": "p", "testo": "Apri o chiudi 1 Porta"}], true)
			if c == "g":
				fatto = await scarta_guasto_qui(i)
			elif c == "p":
				fatto = await apri_chiudi(i, porte_accessibili(p.pos))
			else:
				return false
		"phosphates":
			var c = await scegli_opzione(i, "Fosfati:", [{"id": "r", "testo": "Rinforza 1 Corridoio vuoto"}, {"id": "f", "testo": "Scarta un Incendio"}], true)
			if c == "r":
				fatto = await rinforza(i, func(k): return p.pos in Mappa.estremi(k))
			elif c == "f":
				stanze[p.pos].fuoco = false
			else:
				return false
		"oxygen_tank":
			var c = await scegli_opzione(i, "Bombola d'ossigeno:", [{"id": "3", "testo": "Ottieni 3 Ossigeno"}, {"id": "t", "testo": "Ottieni 1 segnalino Ossigeno"}])
			if c == "3":
				guadagna_ossigeno(i, 3)
			else:
				metti_gettone(i, "O")
		"duct_tape":
			fatto = await scarta_guasto_qui(i)
		"military_taser":
			var c = await scegli_opzione(i, "Taser:", [{"id": "r", "testo": "Respingi 1 Intruso"}, {"id": "s", "testo": "Un personaggio scarta la mano"}], true)
			if c == "r":
				var op = op_intrusi_stanza(p.pos)
				if op.is_empty():
					return false
				await respingi(intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op)), i)
			elif c == "s":
				var opp = []
				for j in ordine_turno():
					opp.append({"id": j, "testo": pg[j].nome})
				var j = int(await scegli_opzione(i, "Chi scarta la mano?", opp))
				pg[j].scarti.append_array(pg[j].mano.filter(func(cc): return cc.k == "azione"))
				pg[j].mano = pg[j].mano.filter(func(cc): return cc.k != "azione")
			else:
				return false
		"remote_detonator":
			var sez = Mappa.sezione(p.pos)
			var op = op_stanze(func(s): return Mappa.sezione(s) == sez and stanze[s].sic > 0)
			if op.is_empty():
				info("Nessuna stanza con segnalino Sicurezza nella tua Sezione.")
				return false
			var s = await scegli_opzione(i, "Quale stanza fai esplodere?", op, true)
			if s == null:
				return false
			stanze[s].sic -= 1
			for x in intrusi_in(s):
				await infliggi(x, 1, i)
			for j in pg_in(s):
				perdi_salute(j, 3)
		"ammo_magazine":
			metti_gettone(i, "M")
		"exploring_drone", "exploration_drone":
			var op = op_corridoi(p.pos, func(k): return inesplorato(k) and puo_attraversare(i, k))
			if op.is_empty():
				info("Nessun Corridoio inesplorato.")
				return false
			var k = await scegli_opzione(i, "Il drone esplora quale Corridoio?", op, true)
			if k == null:
				return false
			await esplora(-1, k, p.pos, false, false, false)
		"flashbang":
			var op = op_corridoi(p.pos, func(k): return puo_attraversare(i, k))
			var k = await scegli_opzione(i, "Dove ti muovi?", op, true)
			if k == null:
				return false
			scarta_oggetto(i, o)
			await muovi(i, k, {"no_opportunita": true})
			return true
		"grenade":
			var c = await scegli_opzione(i, "Granata:", [{"id": "l", "testo": "Lancia in un Corridoio adiacente"}, {"id": "t", "testo": "Ottieni 1 segnalino Granata"}])
			if c == "l":
				var op = op_corridoi(p.pos, func(k): return not porta_chiusa(k))
				if op.is_empty():
					return false
				await granata(i, await scegli_opzione(i, "In quale Corridoio?", op))
			else:
				metti_gettone(i, "G")
		"aa_codes":
			aa.reverse()
			if not await si_no(i, "Segnalini antiaereo: in cima ora c'è %s. Va bene così?" % ("ATTIVO" if aa[0] else "INATTIVO")):
				aa.reverse()
			info("%s riprogramma l'antiaereo." % p.nome)
		"log_codes":
			var opp = []
			for j in ordine_turno():
				if j != i:
					opp.append({"id": j, "testo": pg[j].nome})
			if opp.is_empty():
				return false
			var j = int(await scegli_opzione(i, "Di chi guardi gli Obiettivi?", opp))
			var t = ", ".join(pg[j].obiettivi.map(func(ob): return ob.nome))
			await scegli_opzione(i, "Obiettivi di %s: %s" % [pg[j].nome, t], [{"id": "ok", "testo": "Ho visto"}, {"id": "ok2", "testo": "Chiudi"}])
		"portable_barrier":
			fatto = await apri_chiudi(i, porte_accessibili(p.pos, false, true))
		"els_codes":
			var op = []
			for s in ["A", "B", "C"]:
				op.append({"id": s, "testo": ("Disattiva" if supporto[s] else "Attiva") + " il Supporto vitale della Sezione " + s})
			if supporto_rimosso:
				return false
			var s = await scegli_opzione(i, "Codici di emergenza:", op)
			supporto[s] = not supporto[s]
		"caffeine":
			pesca(i, 3)
		"medkit":
			var c = await scegli_opzione(i, "Kit medico:", [{"id": "s", "testo": "Recupera 2 Salute"}, {"id": "t", "testo": "Ottieni 1 segnalino Medikit"}])
			if c == "s":
				recupera_salute(i, 2)
			else:
				metti_gettone(i, "K")
		"medkit_heavy":
			await scarta_ferita(i)
			recupera_salute(i, 3)
		"heavy_oxygen_tank":
			guadagna_ossigeno(i, 7)
		"adrenaline":
			pesca(i, 1)
			p.adrenalina = true
			info("%s è pieno di adrenalina: può compiere quante Azioni vuole." % p.nome)
		"antiseptic":
			var cs = p.mano.filter(func(c): return c.k == "contam")
			if cs.is_empty():
				info("Nessuna Contaminazione in mano.")
				return false
			p.mano.erase(cs[0])
		"contamination_codes":
			var s = await scegli_opzione(i, "Quale stanza isoli?", op_stanze(func(_s): return true), true)
			if s == null:
				return false
			for k in corridoi_di(s):
				if corridoi[k].porta_slot and corridoi[k].porta != "distrutta":
					corridoi[k].porta = "chiusa"
		"medical_stapler":
			var c = await scegli_opzione(i, "Suturatrice:", [{"id": "f", "testo": "Scarta 1 Ferita grave"}, {"id": "s", "testo": "Recupera 2 Salute"}])
			if c == "f":
				await scarta_ferita(i)
			else:
				recupera_salute(i, 2)
		"stimulants":
			var c = await scegli_opzione(i, "Stimolanti:", [{"id": "s", "testo": "Recupera 2 Salute"}, {"id": "c", "testo": "Pesca 2 carte Azione"}])
			if c == "s":
				recupera_salute(i, 2)
			else:
				pesca(i, 2)
		"entrenching_tool":
			var c = await scegli_opzione(i, "Badile:", [{"id": "p", "testo": "Distruggi 1 Porta"}, {"id": "s", "testo": "Metti 2 segnalini Sicurezza"}], true)
			if c == "p":
				fatto = await distruggi_porta(i)
			elif c == "s":
				metti_sicurezza(p.pos, 2)
			else:
				return false
			return fatto
		"security_control":
			var sez = Mappa.sezione(p.pos)
			var op = op_stanze(func(s): return Mappa.sezione(s) == sez and stanze[s].sic > 0)
			if op.is_empty():
				return false
			var s = await scegli_opzione(i, "Da quale stanza?", op, true)
			if s == null:
				return false
			stanze[s].sic -= 1
			var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(s))
			var v = DADO_RAFFICA[rng.randi_range(0, 5)]
			dado.emit("raffica", v)
			await colpi_corridoio(k, 4 if v is String else int(v), i)
			if v is String:
				await guasta_oggetto(i, o)
			return true
		"rpg":
			var op = op_stanze(func(s): return s in stanze_vicine(p.pos))
			var s = await scegli_opzione(i, "Lanciarazzi: quale stanza vicina?", op, true)
			if s == null:
				return false
			for k in corridoi_di(s):
				if corridoi[k].porta_slot and corridoi[k].porta == "chiusa":
					corridoi[k].porta = "distrutta"
				for x in intrusi_corr(k):
					await colpi_corridoio(k, 1, i)
			for x in intrusi_in(s):
				await infliggi(x, 1, i)
			for j in pg_in(s):
				perdi_salute(j, 3)
		"portable_device":
			await usa_stanza(i, true)
			return true
		"engineering_equipment":
			var c = await scegli_opzione(i, "Attrezzatura del genio:", [{"id": "g", "testo": "Scarta un Malfunzionamento o un Incendio"}, {"id": "r", "testo": "Toglila dal gioco e rinforza un Corridoio"}], true)
			if c == "g":
				if stanze[p.pos].fuoco:
					stanze[p.pos].fuoco = false
				else:
					fatto = await scarta_guasto_qui(i)
				return fatto
			elif c == "r":
				fatto = await rinforza(i, func(k): return p.pos in Mappa.estremi(k))
				if fatto:
					p.zaino.erase(o)
				return fatto
			return false
		"motion_tracker":
			var lst = corridoi.keys().filter(func(k): return corridoi[k].seg)
			if lst.is_empty():
				info("Nessun Rumore nella Struttura.")
				return false
			var op = []
			for k in ordina_corridoi(lst):
				op.append({"id": k, "testo": "Rumore nel Corridoio %d" % corridoi[k].id, "corr": k})
			var k = await scegli_opzione(i, "Quale Rumore?", op, true)
			if k == null:
				return false
			togli_rumore(k)
			var v = DADO_RUMORE[rng.randi_range(0, 9)]
			dado.emit("rumore", v)
			if not (v is String) and int(v) == corridoi[k].rumore:
				info("Il rilevatore individua qualcosa!", "pericolo")
				await risolvi_rumore(k)
			return true
		_:
			info("Questo Oggetto non si usa così.")
			return false
	if fatto and "uso_singolo" in o.tratti:
		scarta_oggetto(i, o)
	return fatto

# =====================================================================
#  Stanze
# =====================================================================

func stanza_usabile(i: int, s: String, forza := false) -> bool:
	if not stanze.has(s):
		return false
	if lander == "atterrato" and lander_stanza == s:
		return true
	if stanze[s].guasto and not forza:
		return false
	var id: String = stanze[s].def
	match id:
		"landing_zone":
			return true
		"hibernatorium":
			return hib_attivo
		"nest":
			return not nido_distrutto and uova > 0
		"server":
			return true
		"shelter":
			return not pg[i].larva
	return true

func usa_stanza(i: int, forza := false) -> bool:
	var p: Dictionary = pg[i]
	var s: String = p.pos
	var id: String = stanze[s].def
	info("%s usa %s." % [p.nome, nome_stanza(s)])
	# Lander fatto atterrare dal Pilota in un'altra stanza: ci si sale come dalla Zona d'atterraggio
	if lander == "atterrato" and lander_stanza == s and id != "landing_zone":
		if await si_no(i, "Il Lander è atterrato qui: tiri per il Rumore e sali a bordo?"):
			await tiro_rumore(i)
			if p.stato == "attivo" and intrusi_in(s).is_empty():
				p.stato = "lander"
				info("%s sale sul Lander." % p.nome)
			return true
	match id:
		"landing_zone":
			var op = []
			if lz_scorte.values().any(func(n): return n > 0):
				op.append({"id": "rif", "testo": "Riempi la Cintura (restano %d Mun., %d Gran., %d Oss., %d Med.)" % [lz_scorte.M, lz_scorte.G, lz_scorte.O, lz_scorte.K]})
			if lander == "atterrato" and lander_stanza == s:
				op.append({"id": "sali", "testo": "Tira per il Rumore e sali sul Lander"})
			var c = await scegli_opzione(i, "Zona d'atterraggio:", op, true)
			if c == "rif":
				for t in ["M", "G", "O", "K"]:
					pass
				var vuoti = p.cintura.filter(func(g): return g == null).size()
				for k in vuoti:
					var scelte_lz = [{"id": "M", "testo": "Munizioni"}, {"id": "G", "testo": "Granata"}, {"id": "O", "testo": "Ossigeno"}, {"id": "K", "testo": "Medikit"}]
					if true:
						scelte_lz = scelte_lz.filter(func(o): return lz_scorte[o.id] > 0)
						if scelte_lz.is_empty():
							info("Le scorte della Zona d'atterraggio sono finite.")
							break
					var t = await scegli_opzione(i, "Quale segnalino prendi?", scelte_lz)
					lz_scorte[t] -= 1
					for j in 4:
						if p.cintura[j] == null:
							p.cintura[j] = {"t": t, "v": 2} if t == "M" else {"t": t}
							break
			elif c == "sali":
				await tiro_rumore(i)
				if p.stato == "attivo" and intrusi_in(s).is_empty():
					p.stato = "lander"
					info("%s sale sul Lander." % p.nome)
			else:
				return false
		"hibernatorium":
			await tiro_rumore(i)
			if p.stato == "attivo" and intrusi_in(s).is_empty():
				p.stato = "ibernato"
				p.fuga = "ibernato"
				info("%s si chiude in una capsula di ibernazione." % p.nome, "fuga")
			else:
				info("L'ibernazione fallisce: c'è un Intruso!", "pericolo")
		"escape_shuttle":
			await tiro_rumore(i)
			if p.stato == "attivo" and intrusi_in(s).is_empty():
				p.stato = "fuggito"
				p.fuga = "navetta"
				uova_fuori += p.uova
				if p.dati:
					dati_fuori += 1
				p.contam_fuori = conta_contaminazioni(p)
				info("%s fugge con la Navetta di salvataggio!" % p.nome, "fuga")
			else:
				info("La fuga fallisce: c'è un Intruso!", "pericolo")
		"surgery":
			if p.get("stato_xyr", "") == "marked" and await si_no(i, "Sala operatoria: togli lo Status «Segnato» invece dell'effetto normale?"):
				togli_status(i)
				return true
			var c = await scegli_opzione(i, "Sala operatoria:", [{"id": "o", "testo": "Operazione completa (scarti la mano, togli la Larva)"}, {"id": "f", "testo": "Scarta 1 Ferita grave"}], true)
			if c == "o":
				p.scarti.append_array(p.mano)
				p.mano = []
				p.larva = false
				var tutte: Array = p.mazzo + p.scarti
				p.mazzo = tutte.filter(func(cc): return cc.k != "contam")
				p.scarti = []
				for cc in tutte:
					if cc.k == "contam" and not cc.infetta:
						p.scarti.append(cc)
				mescola(p.mazzo)
				info("%s si sottopone all'operazione: niente più Larva e contaminazioni infette." % p.nome)
			elif c == "f":
				await scarta_ferita(i)
			else:
				return false
		"drilling":
			var base: String = robot.pos
			var op = []
			for d in Mappa.DIREZIONI:
				var v = Mappa.vicina(base, d)
				if v != "" and not corridoi.has(Mappa.chiave_corr(base, v)):
					op.append({"id": v, "testo": "Nuovo Corridoio verso " + (nome_stanza(v) if stanze.has(v) else "zona inesplorata") + Mappa.dove(base, v), "stanza": v})
			if op.is_empty():
				return false
			var v = await scegli_opzione(i, "Dove perfori?", op, true)
			if v == null:
				return false
			piazza_corridoio(base, v)
		"lsc_a", "lsc_b", "lsc_c":
			var sez = id.substr(4, 1).to_upper()
			var op = []
			if not supporto_rimosso:
				op.append({"id": "lsv", "testo": ("Disattiva" if supporto[sez] else "Attiva") + " il Supporto vitale " + sez})
			if id == "lsc_a":
				op.append({"id": "fuoco", "testo": "Togli 1 Incendio"})
			elif id == "lsc_b" and not aa_rimossi:
				op.append({"id": "aa", "testo": "Guarda e riordina i segnalini Antiaereo"})
			elif id == "lsc_c":
				op.append({"id": "hib", "testo": ("Disattiva" if hib_attivo else "Attiva") + " l'Ibernatorio"})
			var c = await scegli_opzione(i, nome_stanza(s) + ":", op, true)
			match str(c):
				"lsv":
					supporto[sez] = not supporto[sez]
					info("Supporto vitale %s %s." % [sez, "ATTIVO" if supporto[sez] else "inattivo"])
				"fuoco":
					var ops = op_stanze(func(x): return stanze[x].fuoco)
					if ops.is_empty():
						return false
					var x = await scegli_opzione(i, "Quale Incendio spegni?", ops)
					stanze[x].fuoco = false
				"aa":
					aa_visto = true
					info("%s controlla i segnalini Antiaereo." % p.nome)
					var ok = await si_no(i, "Antiaereo: in cima c'è %s, sotto %s. Vuoi invertirli?" % ["ATTIVO" if aa[0] else "INATTIVO", "ATTIVO" if aa[1] else "INATTIVO"])
					if ok:
						aa.reverse()
				"hib":
					hib_attivo = not hib_attivo
					info("Ibernatorio %s." % ("ATTIVO" if hib_attivo else "spento"))
				_:
					return false
		"server":
			var op = []
			if not p.dati:
				op.append({"id": "dati", "testo": "Prendi un segnalino Dati"})
			for x in op_stanze(func(z): return z != s and ha_computer(z) and not stanze[z].guasto):
				op.append({"id": x.id, "testo": "Usa a distanza " + x.testo, "stanza": x.id})
			var c = await scegli_opzione(i, "Sala server:", op, true)
			if c == null:
				return false
			if c == "dati":
				p.dati = true
				info("%s scarica i Dati." % p.nome)
			else:
				var vecchia: String = p.pos
				p.pos = c
				await usa_stanza(i, true)
				if p.stato == "attivo" and p.pos == c:
					p.pos = vecchia
		"cooling":
			if auto_rimossa or auto_round >= 0:
				info("L'Autodistruzione non si può attivare.")
				return false
			auto_round = round + 5
			info("PROCEDURA DI AUTODISTRUZIONE ATTIVATA: la Struttura esploderà al round %d!" % auto_round, "morte")
		"nest":
			uova -= 1
			p.uova += 1
			info("%s prende un Uovo." % p.nome)
			if uova <= 0:
				nido_distrutto = true
				info("Il Nido è distrutto!", "uccisione")
			await tiro_rumore(i)
		"reactor":
			supporto_rimosso = true
			for k in supporto:
				supporto[k] = false
			auto_rimossa = true
			auto_round = -1
			aa_rimossi = true
			reattore_spento = true
			info("Il Reattore viene spento: niente più energia nella Struttura.", "pericolo")
		"security_robot":
			var c = await scegli_opzione(i, "Sala del robot:", [{"id": "s", "testo": "1 segnalino Sicurezza nella stanza del Robot"}, {"id": "r", "testo": "Rinforza un Corridoio vicino al Robot"}], true)
			if c == "s":
				metti_sicurezza(robot.pos, 1)
			elif c == "r":
				return await rinforza(i, func(k): return robot.pos in Mappa.estremi(k))
			else:
				return false
		"alarm":
			var lst = corridoi.keys().filter(func(k): return corridoi[k].seg)
			if lst.is_empty():
				return false
			var op = []
			for k in ordina_corridoi(lst):
				op.append({"id": k, "testo": "Rumore nel Corridoio %d" % corridoi[k].id, "corr": k})
			var k = await scegli_opzione(i, "Quale Rumore?", op, true)
			if k == null:
				return false
			if await si_no(i, "Risolverlo (sì) o toglierlo (no)?"):
				await risolvi_rumore(k)
			else:
				togli_rumore(k)
		"door_control":
			var cambi = 0
			while true:
				var lst = tutte_porte()
				if lst.is_empty():
					break
				var op = [{"id": "fine", "testo": "Ho finito"}]
				for k in lst:
					op.append({"id": k, "testo": ("Apri" if corridoi[k].porta == "chiusa" else "Chiudi") + " Corridoio %d" % corridoi[k].id, "corr": k})
				var k = await scegli_opzione(i, "Controllo porte:", op)
				if k == null or k == "fine":
					break
				corridoi[k].porta = "" if corridoi[k].porta == "chiusa" else "chiusa"
				cambi += 1
				if cambi > 20:
					break
		"decontamination":
			p.scarti.append_array(p.mano)
			p.mano = []
			perdi_ossigeno(i, 2)
			p.mazzo = p.mazzo.filter(func(c): return c.k != "contam")
			p.scarti = p.scarti.filter(func(c): return c.k != "contam")
			info("%s si decontamina." % p.nome)
		"shelter":
			p.mano = p.mano.filter(func(c): return c.k != "contam")
		"emergency":
			var c = await scegli_opzione(i, "Pronto soccorso:", [{"id": "s", "testo": "Recupera 2 Salute"}, {"id": "f", "testo": "Scarta 1 Ferita grave"}], true)
			if c == "s":
				recupera_salute(i, 2)
			elif c == "f":
				await scarta_ferita(i)
			else:
				return false
		"military_lab":
			var c = await scegli_opzione(i, "Laboratorio:", [{"id": "m", "testo": "Ottieni Munizioni"}, {"id": "e", "testo": "Pesca 2 Equipaggiamenti di supporto"}], true)
			if c == "m":
				while metti_gettone(i, "M"):
					pass
			elif c == "e":
				var pesc = []
				for k in 2:
					var o = pesca_da("supporto")
					if o != null:
						pesc.append(o)
				var op = []
				for j in pesc.size():
					op.append({"id": j, "testo": pesc[j].nome + " - " + pesc[j].testo, "img": pesc[j].img})
				var k = await scegli_opzione(i, "Quale tieni?", op)
				await ottieni_oggetto(i, pesc[int(k)])
			else:
				return false
		"sprinklers":
			var c = await scegli_opzione(i, "Quale Sezione?", [{"id": "A", "testo": "Sezione A"}, {"id": "B", "testo": "Sezione B"}, {"id": "C", "testo": "Sezione C"}], true)
			if c == null:
				return false
			for x in stanze:
				if Mappa.sezione(x) == c:
					stanze[x].fuoco = false
		"armory":
			var t = 0
			while t < 8:
				var c = await scegli_opzione(i, "Armeria: cosa prendi?", [{"id": "M", "testo": "Munizioni"}, {"id": "G", "testo": "Granata"}, {"id": "fine", "testo": "Basta così"}])
				if c == "fine" or c == null or not metti_gettone(i, c):
					break
				t += 1
		"technical_corridor":
			var s2 = await scegli_opzione(i, "In quale stanza ti sposti?", op_stanze(func(z): return z != s and stanza_scoperta(z)), true)
			if s2 == null:
				return false
			p.pos = s2
			var c = pesca_da("attacchi")
			if c != null:
				info("Il corridoio tecnico è pericoloso: %s." % c.nome, "pericolo")
				scarti.attacchi.append(c)
				if neo():
					await risolvi_attacco_neo(c.e3, {}, i)
				else:
					await risolvi_attacco(c.adulto, {}, i)
		"supply":
			await cerca(i, "GRV", 2)
		"gunnery":
			var op = op_stanze(func(z): return "R" in icone_oggetto(z) and not stanze[z].guasto)
			var z = await scegli_opzione(i, "Da quale stanza spara l'artiglieria?", op, true)
			if z == null:
				return false
			var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(z))
			var v = DADO_RAFFICA[rng.randi_range(0, 5)]
			dado.emit("raffica", v)
			await colpi_corridoio(k, 4 if v is String else int(v), i)
		"pressure":
			var op = []
			for x in intrusi:
				if x.get("tipo", "") == "Y":
					continue
				op.append({"id": x.id, "testo": nome_x(x) + " in " + (nome_stanza(x.st) if x.st != "" else "Corridoio %d" % corridoi[x.co].id), "stanza": x.st, "corr": x.co})
			if op.is_empty():
				return false
			var x = intruso_da_id(await scegli_opzione(i, "Quale Intruso sposti?", op, true))
			if x.is_empty():
				return false
			var n = ("s:" + x.st) if x.st != "" else ("c:" + x.co)
			var op2 = []
			for m in nodi_vicini(n):
				if m.begins_with("s:"):
					op2.append({"id": m, "testo": nome_stanza(m.substr(2)), "stanza": m.substr(2)})
				else:
					op2.append({"id": m, "testo": "Corridoio %d" % corridoi[m.substr(2)].id, "corr": m.substr(2)})
			var m = await scegli_opzione(i, "Dove lo sposti?", op2)
			if str(m).begins_with("s:"):
				x.st = str(m).substr(2)
				x.co = ""
				await entra_in_stanza(x, x.st)
			else:
				x.st = ""
				x.co = str(m).substr(2)
	return true

func conta_contaminazioni(p: Dictionary) -> int:
	var n = 0
	for c in p.mazzo + p.scarti + p.mano:
		if c.k == "contam":
			n += 1
	return n

# =====================================================================
#  Robot
# =====================================================================

func robot_attivabile(i: int) -> bool:
	if not robot.rivelato or robot.guasto:
		return false
	return true

func attiva_robot(i: int) -> bool:
	var c: Dictionary = robot.carta
	var op = [{"id": "muovi", "testo": "Muovi il Robot (fino a %d volte)" % c.mosse}]
	match c.id:
		"exploration":
			op.append({"id": "esplora", "testo": "Esplora con il Robot un Corridoio inesplorato"})
		"server":
			if ha_computer(robot.pos):
				op.append({"id": "usa", "testo": "Usa la stanza del Robot"})
		"technical":
			op.append({"id": "rip", "testo": "Scarta un Malfunzionamento o un Incendio nella stanza del Robot"})
		"securing":
			op.append({"id": "porta", "testo": "Apri o chiudi 1 Porta accessibile al Robot"})
			op.append({"id": "sic", "testo": "2 segnalini Sicurezza nella stanza del Robot"})
		"medical":
			op.append({"id": "cura", "testo": "Cura un personaggio nella stanza del Robot"})
		"military":
			op.append({"id": "raffica", "testo": "Raffica da un Corridoio vicino al Robot"})
	var scelta = await scegli_opzione(i, c.nome + ":", op, true)
	if scelta == null:
		return false
	match scelta:
		"muovi":
			for m in c.mosse:
				var opm = [{"id": "fine", "testo": "Basta"}]
				for k in corridoi_di(robot.pos):
					var o = altro_capo(k, robot.pos)
					if stanze.has(o) and not porta_chiusa(k) and (o != Mappa.IBERNATORIO or hib_scoperto):
						opm.append({"id": o, "testo": "Robot verso " + nome_stanza(o), "stanza": o})
				var dove = await scegli_opzione(i, "Dove va il Robot?", opm)
				if dove == null or dove == "fine":
					break
				robot.pos = dove
				controlla_robot_reattore()
				cambiato.emit()
		"esplora":
			var opk = op_corridoi(robot.pos, func(k): return inesplorato(k) and not porta_chiusa(k))
			if opk.is_empty():
				return false
			var k = await scegli_opzione(i, "Quale Corridoio?", opk)
			var nuova = await esplora(-1, k, robot.pos, false, false, false)
			if nuova != "":
				robot.pos = nuova
		"usa":
			var vecchia: String = pg[i].pos
			pg[i].pos = robot.pos
			await usa_stanza(i, true)
			if pg[i].stato == "attivo":
				pg[i].pos = vecchia
		"rip":
			stanze[robot.pos].fuoco = false
			stanze[robot.pos].guasto = false
		"porta":
			await apri_chiudi(i, porte_accessibili(robot.pos))
		"sic":
			metti_sicurezza(robot.pos, 2)
		"cura":
			var opp = []
			for j in pg_in(robot.pos):
				opp.append({"id": j, "testo": pg[j].nome})
			if opp.is_empty():
				return false
			var j = int(await scegli_opzione(i, "Chi curi?", opp))
			if not pg[j].ferite.is_empty() and await si_no(i, "Scartare una Ferita grave (sì) o recuperare 2 Salute (no)?"):
				await scarta_ferita(j)
			else:
				recupera_salute(j, 2)
		"raffica":
			var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(robot.pos))
			var v = DADO_RAFFICA[rng.randi_range(0, 5)]
			dado.emit("raffica", v)
			await colpi_corridoio(k, 4 if v is String else int(v), i)
			if v is String:
				robot.guasto = true
	return true

# =====================================================================
#  Carte Azione
# =====================================================================

func carta_giocabile(i: int, c: Dictionary) -> bool:
	if c.get("inf", false):
		return sang() and infezione_giocabile(i, c)
	if c.k != "azione":
		return false
	if c.get("nc", false) and in_combattimento(i):
		return false
	var p: Dictionary = pg[i]
	match c.id:
		"hippocratic_oath":
			return intrusi_in(p.pos).size() > 0 and pg_in(p.pos).any(func(j): return j != i and not pg[j].ferite.is_empty())
		"weak_spots":
			return not intrusi_in(p.pos).is_empty()
		"combat_drugs":
			return conta_gettoni(p, "K") > 0
		"explosives", "pyrotechnics":
			return true
		"continuous_fire":
			for a in armi(p):
				if a.id == "bf_gun" and munizioni_arma(p, a) > 0:
					return true
			return false
		"forcing_fire":
			return armi(p).any(func(a): return arma_a_distanza_pronta(p, a) and "senza_munizioni" not in a.tratti) and not intrusi_in(p.pos).is_empty()
		"computer_skills", "computer_skills_c":
			return ha_computer(p.pos)
		"field_surgery":
			return pg_in(p.pos).any(func(j): return not pg[j].ferite.is_empty()) and carte_pagabili(p).size() >= 2
		"basic_secure", "duck_and_cover", "tactical_retreat", "always_prepared":
			return carte_pagabili(p).size() >= 2
		"uav_autodestruction", "defense_systems", "uav_exploration":
			return not uav.is_empty()
		"pickup_delivery":
			return not uav.is_empty()
		"hold_position":
			return stanze[p.pos].sic >= 2
		"one_by_one":
			return armi(p).any(func(a): return a.id == "sniper_rifle" and not a.guasto and munizioni_arma(p, a) > 0)
		"headshot":
			return carte_pagabili(p).size() >= 2 and armi(p).any(func(a): return a.id == "sniper_rifle" and not a.guasto and munizioni_arma(p, a) > 0) \
				and stanze_vicine(p.pos).any(func(v): return not intrusi_in(v).is_empty())
		"nerves_of_steel", "inconspicuous":
			return false
		"taking_aim":
			return (not intrusi_in(p.pos).is_empty() and armi(p).any(func(a): return arma_a_distanza_pronta(p, a))) \
				or (armi(p).any(func(a): return pronta_raffica(p, a)) and corridoi_di(p.pos).any(func(k): return not porta_chiusa(k)))
		"fanning":
			return armi(p).any(func(a): return a.id == "old_six_shooter" and munizioni_arma(p, a) > 0)
		"fistful_of_bullets":
			return armi(p).any(func(a): return a.id == "old_six_shooter")
		"bash_with_barrel":
			return not intrusi_in(p.pos).is_empty() and armi(p).any(func(a): return a.id == "old_six_shooter")
		"authority":
			return pg.any(func(q): return q.i != i and q.stato == "attivo" and (q.pos == p.pos or q.pos in stanze_vicine(p.pos)))
		"piloting":
			return robot.pos == p.pos or (lander == "atterrato" and lander_stanza == p.pos) or lander == "volo"
		"connection":
			return ha_computer(p.pos) or robot.pos == p.pos
		"reconnaissance":
			return corridoi_di(p.pos).any(func(k): return inesplorato(k) and puo_attraversare(i, k))
		"scavenging":
			return icone_oggetto(p.pos) != ""
		"adrenaline_c":
			return not intrusi_in(p.pos).is_empty()
		"technical_corridors":
			return icone_oggetto(p.pos).contains("G") and carte_pagabili(p).size() >= 2
		"full_auto":
			return armi(p).any(func(a): return a.id == "soldier_gun" and arma_a_distanza_pronta(p, a))
		"risk_assessment", "intranet":
			return ha_computer(p.pos)
		"blocking_access":
			return ha_computer(p.pos)
		"override":
			return ha_computer(p.pos) or armi(p).any(func(a): return a.id == "smart_gun" and a.guasto)
		"weird_metabolism":
			return p.mano.any(func(c2): return c2.k == "contam") or stanze[p.pos].def == "nest"
		"jury_rigging":
			return carte_pagabili(p).size() >= 2 and tutti_oggetti(p).any(func(o): return o.get("mazzo", "") == "G")
		"desperate_attack":
			return not intrusi_in(p.pos).is_empty()
		"distraction":
			return not tutti_oggetti(p).is_empty() or p.cintura.any(func(g): return g != null)
		"vents":
			return carte_pagabili(p).size() >= 2
		"overmind":
			return carte_pagabili(p).size() >= 2 and p.get("tessuti", 0) > 0
		"vivisection":
			return p.armatura != null and p.armatura.id == "probe_arm" and (not intrusi_in(p.pos).is_empty() or p.armatura.guasto)
		"takeover":
			return pg.any(func(q): return q.i != i and q.stato == "attivo" and q.get("connessione", false) and Mappa.sezione(q.pos) == Mappa.sezione(p.pos))
	return true

func scegli_arma(i: int, testo: String, filtro: Callable):
	var p: Dictionary = pg[i]
	var lst = armi(p).filter(filtro)
	if lst.is_empty():
		return null
	var op = []
	for a in lst:
		op.append({"id": lst.find(a), "testo": a.nome + (" (Munizioni %d)" % munizioni_arma(p, a) if munizioni_arma(p, a) < 90 else "")})
	var k = await scegli_opzione(i, testo, op, true)
	if k == null:
		return null
	return lst[int(k)]

## Sparo completo (scelta arma e bersaglio). false se annullato/impossibile
func azione_sparo(i: int, rilancio := false) -> bool:
	var p: Dictionary = pg[i]
	if intrusi_in(p.pos).is_empty():
		return false
	var a = await scegli_arma(i, "Con quale Arma spari?", func(x): return arma_a_distanza_pronta(p, x))
	if a == null:
		return false
	if a.id == "flamethrower" and not supporto_attivo(Mappa.sezione(p.pos)):
		if p.oss <= 0:
			return false
		perdi_ossigeno(i, 1)
	var bersagli = op_intrusi_stanza(p.pos)
	if i == alleanza_pg:
		bersagli = bersagli.filter(func(o): return intruso_da_id(o.id).get("tipo", "") != "Y")
	if bersagli.is_empty():
		return false
	var x = intruso_da_id(await scegli_opzione(i, "A chi spari?", bersagli))
	if a.id == "sawed_off" and x.t == "adulto" and await si_no(i, "Canne mozze: spendere 1 Munizione per respingere l'Adulto invece di sparare?"):
		spendi_munizioni(p, a)
		await respingi(x, i)
		return true
	await sparo(i, a, x, rilancio)
	return true

func azione_raffica(i: int, rilancio := false, corr := "") -> bool:
	var p: Dictionary = pg[i]
	var a = await scegli_arma(i, "Con quale Arma spari la Raffica?", func(x): return pronta_raffica(p, x))
	if a == null:
		return false
	if a.id == "flamethrower" and not supporto_attivo(Mappa.sezione(p.pos)):
		if p.oss <= 0:
			return false
		perdi_ossigeno(i, 1)
	var k = corr
	if k == "":
		var op = op_corridoi(p.pos, func(kk): return not porta_chiusa(kk) and not intrusi_corr(kk).is_empty())
		if op.is_empty():
			op = op_corridoi(p.pos, func(kk): return not porta_chiusa(kk))
		k = await scegli_opzione(i, "In quale Corridoio?", op, true)
		if k == null:
			return false
	if a.id == "grenade_launcher_rifle":
		while a.gettoni.any(func(g): return g != null and g.t == "G"):
			if not await si_no(i, "Lanciare una Granata dal fucile lanciagranate?"):
				break
			for j in a.gettoni.size():
				if a.gettoni[j] != null and a.gettoni[j].t == "G":
					a.gettoni[j] = null
					break
			await granata(i, k)
	await raffica(i, a, k)
	return true

func azione_corpo(i: int) -> bool:
	var p: Dictionary = pg[i]
	if intrusi_in(p.pos).is_empty():
		return false
	var x = intruso_da_id(await scegli_opzione(i, "Chi attacchi in corpo a corpo?", op_intrusi_stanza(p.pos), true))
	if x.is_empty():
		return false
	var a = null
	var mischia = armi(p).filter(func(o): return "mischia" in o.tratti and not o.guasto)
	if not mischia.is_empty():
		a = mischia[0]
	await corpo_a_corpo(i, x, a)
	return true

func azione_muovi(i: int, op := {}, filtro := Callable()) -> bool:
	var p: Dictionary = pg[i]
	var lst = op_corridoi(p.pos, func(k): return puo_attraversare(i, k) and (not filtro.is_valid() or filtro.call(k)))
	if lst.is_empty():
		info("Non ci sono Corridoi percorribili.")
		return false
	var k = await scegli_opzione(i, "Attraverso quale Corridoio ti muovi?", lst, true)
	if k == null:
		return false
	await muovi(i, k, op)
	return true

## gioca la carta c dalla mano. Restituisce false se annullata (la carta torna in mano)
func gioca_carta(i: int, c: Dictionary) -> bool:
	if c.get("inf", false):
		return await gioca_infezione(i, c)
	var p: Dictionary = pg[i]
	var ok = true
	p.mano.erase(c)
	info("%s gioca %s." % [p.nome, c.nome])
	match c.id:
		"demolition":
			var s = await scegli_opzione(i, c.nome, [{"id": "p", "testo": "Distruggi 1 Porta accessibile"}, {"id": "g", "testo": "Metti un Malfunzionamento nella tua stanza"}], true)
			if s == "p":
				ok = await distruggi_porta(i)
			elif s == "g":
				metti_guasto(p.pos)
			else:
				ok = false
		"repairs":
			var s = await scegli_opzione(i, c.nome, [{"id": "g", "testo": "Scarta 1 carta e scarta un Malfunzionamento"}, {"id": "p", "testo": "Apri o chiudi 1 Porta"}], true)
			if s == "g":
				ok = await paga(i, 1) and await scarta_guasto_qui(i)
			elif s == "p":
				ok = await apri_chiudi(i, porte_accessibili(p.pos))
			else:
				ok = false
		"fast_repairs":
			var s = await scegli_opzione(i, c.nome, [{"id": "g", "testo": "Scarta un Malfunzionamento"}, {"id": "p", "testo": "Apri o chiudi 1 Porta"}], true)
			if s == "g":
				ok = await scarta_guasto_qui(i)
			elif s == "p":
				ok = await apri_chiudi(i, porte_accessibili(p.pos))
			else:
				ok = false
		"rest":
			if sang():
				riposo_sang(i)
			var inf = false
			for cc in p.mano:
				if cc.k == "contam" and cc.infetta:
					inf = true
			if inf and not p.larva:
				p.larva = true
				info("La scansione rivela un'infezione: %s ha una Larva!" % p.nome, "morte")
			var resto = []
			for cc in p.mano:
				if cc.k == "contam" and cc.infetta:
					resto.append(cc)
				elif cc.k != "contam":
					resto.append(cc)
			p.mano = resto
			info("%s riposa e scansiona le contaminazioni." % p.nome)
		"secure", "secure_ce", "basic_secure":
			var costo = 1 if c.id == "basic_secure" else 0
			var s = await scegli_opzione(i, c.nome, [{"id": "s", "testo": "Metti 2 segnalini Sicurezza"}, {"id": "r", "testo": ("" if c.id == "secure_ce" else "Scarta 1 carta: ") + "rinforza un Corridoio vuoto"}], true)
			if s == "s":
				ok = await paga(i, costo)
				if ok:
					metti_sicurezza(p.pos, 2)
			elif s == "r":
				ok = await paga(i, 0 if c.id == "secure_ce" else 1) and await rinforza(i, corr_verso_pg_o_robot)
			else:
				ok = false
		"search":
			await cerca(i, icone_oggetto(p.pos))
		"chain_of_command", "fire_at_will", "officer_channel", "stay_calm":
			var opz = [{"id": "lander", "testo": "Sposta il Lander di 1 casella (ora al round %d)" % lander_round}]
			if lander != "volo":
				opz = []
			opz.append({"id": "comando", "testo": "COMANDO"})
			var s = await scegli_opzione(i, c.nome, opz, true)
			if s == "lander":
				var d = await scegli_opzione(i, "In che direzione?", [{"id": -1, "testo": "Prima (round %d)" % (lander_round - 1)}, {"id": 1, "testo": "Dopo (round %d)" % (lander_round + 1)}])
				lander_round = clampi(lander_round + int(d), round + 1, ULTIMO_ROUND)
				info("Il Lander arriverà al round %d." % lander_round)
			elif s == "comando":
				ok = await esegui_comando(i, c.id)
			else:
				ok = false
		"fanning":
			var arma = armi(p).filter(func(a): return a.id == "old_six_shooter")[0]
			while munizioni_arma(p, arma) > 0:
				var op = []
				for x in intrusi_in(p.pos):
					op.append({"id": "x%d" % x.id, "testo": "1 Colpo a %s nella stanza" % nome_x(x)})
				for k in ordina_corridoi(corridoi_di(p.pos)):
					if not porta_chiusa(k) and not intrusi_corr(k).is_empty():
						op.append({"id": k, "testo": "1 Colpo nel Corridoio verso " + (nome_stanza(altro_capo(k, p.pos)) if stanze.has(altro_capo(k, p.pos)) else "zona inesplorata"), "corr": k})
				if op.is_empty():
					break
				op.append({"id": "basta", "testo": "Basta così (Proiettili: %d)" % munizioni_arma(p, arma)})
				var sc = await scegli_opzione(i, "Fuoco a ventaglio: dove spari il prossimo Proiettile?", op)
				if sc == null or sc == "basta":
					break
				spendi_munizioni(p, arma)
				if str(sc).begins_with("x"):
					await infliggi(intruso_da_id(int(str(sc).substr(1))), 1, i)
				else:
					await colpi_corridoio(sc, 1, i)
		"fistful_of_bullets":
			var arma = armi(p).filter(func(a): return a.id == "old_six_shooter")[0]
			arma.proiettili = mini(6, int(arma.get("proiettili", 0)) + 1)
			var posti = 6 - int(arma.proiettili)
			if posti > 0 and carte_pagabili(p).size() > 0:
				var lst = await chiedi(i, "carte", {"testo": "Per un pugno di proiettili: scarta carte per aggiungere Proiettili (max %d)." % posti, "n": mini(posti, carte_pagabili(p).size()), "min": 0, "filtro": carte_pagabili(p)})
				if lst != null and not lst.is_empty():
					var n: int = lst.size()
					await scarta_indici(i, lst)
					arma.proiettili = mini(6, int(arma.proiettili) + n)
			info("La Vecchia sei colpi ha %d Proiettili." % arma.proiettili)
		"bash_with_barrel":
			var x = intruso_da_id(await scegli_opzione(i, "Chi colpisci con la canna?", op_intrusi_stanza(p.pos)))
			var arma = armi(p).filter(func(a): return a.id == "old_six_shooter")[0]
			await corpo_a_corpo(i, x, arma, {"gratis": true})
		"authority":
			var opp = []
			for q in pg:
				if q.i != i and q.stato == "attivo" and (q.pos == p.pos or q.pos in stanze_vicine(p.pos)):
					opp.append({"id": q.i, "testo": q.nome})
			var j = await scegli_opzione(i, "A chi dai l'ordine?", opp, true)
			if j == null:
				ok = false
			elif not await reazione_comando(int(j)):
				await ordina_azione(i, int(j))
		"piloting":
			var opz = []
			if robot.pos == p.pos or (lander == "atterrato" and lander_stanza == p.pos):
				opz.append({"id": "r", "testo": "Tira il dado Raffica in un Corridoio adiacente"})
			if lander == "volo":
				opz.append({"id": "l", "testo": "Sposta il Lander di 1 casella (ora al round %d)" % lander_round})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "r":
				var k = await scegli_opzione(i, "In quale Corridoio?", op_corridoi(p.pos, func(z): return not porta_chiusa(z)), true)
				if k == null:
					ok = false
				else:
					var v = DADO_RAFFICA[rng.randi_range(0, 5)]
					dado.emit("raffica", v)
					var n: int = 4 if v is String else int(v)
					info("Pilotaggio: %d Colpi nel Corridoio." % n)
					await colpi_corridoio(k, n, i)
			elif sc == "l":
				var d = await scegli_opzione(i, "In che direzione?", [{"id": -1, "testo": "Prima (round %d)" % (lander_round - 1)}, {"id": 1, "testo": "Dopo (round %d)" % (lander_round + 1)}])
				lander_round = clampi(lander_round + int(d), round + 1, ULTIMO_ROUND)
				info("Il Lander arriverà al round %d." % lander_round)
			else:
				ok = false
		"connection":
			var opz = []
			if ha_computer(p.pos) and robot_attivabile(i):
				opz.append({"id": "r", "testo": "Attiva il Robot ovunque sia"})
			if (robot.pos == p.pos or ha_computer(p.pos)) and stanza_usabile(i, p.pos):
				opz.append({"id": "s", "testo": "Usa la Stanza"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "r":
				ok = await attiva_robot(i)
			elif sc == "s":
				ok = await usa_stanza(i)
			else:
				ok = false
		"reconnaissance":
			var lst = op_corridoi(p.pos, func(k): return inesplorato(k) and puo_attraversare(i, k))
			var k = await scegli_opzione(i, "Attraverso quale Corridoio inesplorato?", lst, true)
			if k == null:
				ok = false
			else:
				# si guardano 2 carte Esplorazione: quella scelta va in cima al mazzo, l'altra torna nel mazzo
				var a1 = pesca_da("esplorazione")
				var a2 = pesca_da("esplorazione")
				var scelta = a1
				if a1 != null and a2 != null:
					var op = []
					for e in [a1, a2]:
						op.append({"id": [a1, a2].find(e), "testo": "Esplorazione: " + testo_esplorazione(e)})
					var w = await scegli_opzione(i, "Ricognizione: quale carta Esplorazione usi?", op)
					scelta = a1 if int(w) == 0 else a2
					var altra = a2 if scelta == a1 else a1
					mazzi.esplorazione.append(altra)
					mescola(mazzi.esplorazione)
				if scelta != null:
					mazzi.esplorazione.push_front(scelta)
				await muovi(i, k)
		"scavenging":
			await cerca(i, icone_oggetto(p.pos), 2)
		"adrenaline_c":
			pesca(i, 2)
		"fight_fire":
			var opz = []
			if stanze[p.pos].fuoco:
				opz.append({"id": "via", "testo": "Scarta l'Incendio"})
			if not tutti_oggetti(p).is_empty() or p.cintura.any(func(g): return g != null):
				opz.append({"id": "metti", "testo": "Scarta 1 Oggetto o 1 segnalino per mettere un Incendio"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "via":
				stanze[p.pos].fuoco = false
			elif sc == "metti":
				ok = await scarta_oggetto_o_gettone(i)
				if ok:
					metti_fuoco(p.pos)
			else:
				ok = false
		"technical_corridors":
			var op = op_stanze(func(z): return z != p.pos and icone_oggetto(z).contains("G") and not (stanze[z].def == "hibernatorium" and not hib_scoperto))
			var z = await scegli_opzione(i, "Corridoi tecnici: in quale Stanza ti sposti?", op, true)
			if z == null or not await paga(i, 1):
				ok = false
			else:
				p.pos = z
				info("%s passa dai corridoi tecnici e sbuca in %s." % [p.nome, nome_stanza(z)])
				p.passato = true
				p.azioni = 2
		"full_auto":
			var arma = armi(p).filter(func(a): return a.id == "soldier_gun")[0]
			while arma_a_distanza_pronta(p, arma):
				var op = op_corridoi(p.pos, func(k): return not porta_chiusa(k))
				op.append({"id": "basta", "testo": "Basta così"})
				var k = await scegli_opzione(i, "Raffica continua: in quale Corridoio?", op)
				if k == null or k == "basta":
					break
				await raffica(i, arma, k)
		"risk_assessment":
			if mazzi.eventi.is_empty():
				info("Il mazzo Eventi è vuoto.")
			else:
				var e = mazzi.eventi[0]
				if await si_no(i, "Valutazione dei rischi: il prossimo Evento è «%s». Lo metti in fondo al mazzo?" % e.nome):
					mazzi.eventi.pop_front()
					mazzi.eventi.append(e)
					info("%s sposta in fondo una carta Evento." % p.nome)
		"blocking_access":
			var opz = []
			if stanza_usabile(i, p.pos):
				opz.append({"id": "s", "testo": "Usa la Stanza"})
			opz.append({"id": "g", "testo": "Metti un Malfunzionamento in un'altra Stanza con Computer"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "s":
				ok = await usa_stanza(i)
			elif sc == "g":
				var z = await scegli_opzione(i, "In quale Stanza?", op_stanze(func(q): return q != p.pos and ha_computer(q)), true)
				if z == null:
					ok = false
				else:
					metti_guasto(z)
			else:
				ok = false
		"intranet":
			ok = await usa_stanza_remota(i, func(z): return ha_computer(z))
		"defense_plan":
			var sc = await scegli_opzione(i, c.nome, [{"id": "s", "testo": "Metti fino a 3 segnalini Sicurezza"}, {"id": "r", "testo": "Scarta 1 carta: rinforza un Corridoio vuoto adiacente"}], true)
			if sc == "s":
				metti_sicurezza(p.pos, 3)
			elif sc == "r":
				ok = await paga(i, 1) and await rinforza(i, func(k): return p.pos in Mappa.estremi(k))
			else:
				ok = false
		"stun":
			var opz = []
			for q in pg:
				if q.i != i and q.stato == "attivo" and q.pos == p.pos and carte_pagabili(q).size() <= 3 and modo != "coop":
					opz.append({"id": "p%d" % q.i, "testo": "Stordisci " + q.nome})
			if not intrusi_in(p.pos).is_empty():
				opz.append({"id": "r", "testo": "Malfunzionamento sull'Arma e 1 Contaminazione: Respingi 1 Intruso"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "r":
				var arm = armi(p)
				if not arm.is_empty():
					await guasta_oggetto(i, arm[0])
				aggiungi_contaminazione(i, 1)
				var x = intruso_da_id(await scegli_opzione(i, "Quale Intruso respingi?", op_intrusi_stanza(p.pos)))
				await respingi(x, i)
			elif sc != null:
				var j = int(str(sc).substr(1))
				var q2: Dictionary = pg[j]
				q2.scarti.append_array(q2.mano.filter(func(c2): return c2.k == "azione"))
				q2.mano = q2.mano.filter(func(c2): return c2.k != "azione")
				q2.passato = true
				info("%s stordisce %s, che passa." % [p.nome, q2.nome])
			else:
				ok = false
		"override":
			var opz = []
			if ha_computer(p.pos) and not supporto_rimosso:
				for z in ["A", "B", "C"]:
					opz.append({"id": z, "testo": ("Spegni" if supporto[z] else "Accendi") + " il Supporto vitale " + z})
			for a in armi(p):
				if a.id == "smart_gun" and a.guasto:
					opz.append({"id": "g", "testo": "Scarta il Malfunzionamento dalla Pistola intelligente"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "g":
				for a in armi(p):
					if a.id == "smart_gun":
						a.guasto = false
			elif sc != null:
				supporto[sc] = not supporto[sc]
				info("Supporto vitale %s %s." % [sc, "ATTIVO" if supporto[sc] else "inattivo"])
			else:
				ok = false
		"neural_link":
			var opz = []
			if robot_attivabile(i):
				opz.append({"id": "r", "testo": "Attiva il Robot ovunque sia"})
			for a in armi(p):
				if a.id == "smart_gun" and a.guasto:
					opz.append({"id": "g", "testo": "Scarta il Malfunzionamento dalla Pistola intelligente"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "r":
				ok = await attiva_robot(i)
			elif sc == "g":
				for a in armi(p):
					if a.id == "smart_gun":
						a.guasto = false
			else:
				ok = false
		"weird_metabolism":
			var opz = []
			if p.mano.any(func(c2): return c2.k == "contam"):
				opz.append({"id": "c", "testo": "Scarta 1 Contaminazione per pescare 2 carte"})
			if stanze[p.pos].def == "nest":
				opz.append({"id": "s", "testo": "Recupera 2 Salute"})
				if not p.ferite.is_empty():
					opz.append({"id": "f", "testo": "Scarta 1 Ferita grave"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			match str(sc):
				"c":
					for c2 in p.mano:
						if c2.k == "contam":
							p.mano.erase(c2)
							p.scarti.append(c2)
							break
					pesca(i, 2)
				"s":
					recupera_salute(i, 2)
				"f":
					await scarta_ferita(i)
				_:
					ok = false
		"sensitive_hearing":
			var sez = Mappa.sezione(p.pos)
			var con = ordina_corridoi(corridoi.keys().filter(func(k): return corridoi[k].seg and Mappa.estremi(k).any(func(z): return Mappa.sezione(z) == sez)))
			var senza = ordina_corridoi(corridoi.keys().filter(func(k): return not corridoi[k].seg and intrusi_corr(k).is_empty() and Mappa.estremi(k).any(func(z): return Mappa.sezione(z) == sez)))
			var opz = []
			if not con.is_empty():
				opz.append({"id": "via", "testo": "Scarta un segnalino Rumore"})
			if not senza.is_empty():
				opz.append({"id": "metti", "testo": "Metti un segnalino Rumore"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			var lst = con if sc == "via" else senza
			if sc == null:
				ok = false
			else:
				var op = []
				for k in lst:
					op.append({"id": k, "testo": "Corridoio %s - %s" % [nome_estremo(Mappa.estremi(k)[0]), nome_estremo(Mappa.estremi(k)[1])], "corr": k})
				var k = await scegli_opzione(i, "Quale Corridoio?", op, true)
				if k == null:
					ok = false
				else:
					if sc == "metti":
						await metti_rumore(k)
					else:
						togli_rumore(k)
		"clean_up":
			var opz = []
			if stanze[p.pos].guasto:
				opz.append({"id": "g", "testo": "Scarta il Malfunzionamento della stanza"})
			if stanze[p.pos].fuoco:
				opz.append({"id": "f", "testo": "Scarta l'Incendio della stanza"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "g":
				stanze[p.pos].guasto = false
			elif sc == "f":
				stanze[p.pos].fuoco = false
			else:
				ok = false
		"it_should_work":
			var opz = []
			if stanza_usabile(i, p.pos, true):
				opz.append({"id": "s", "testo": "Usa la Stanza (anche con un Malfunzionamento)"})
			for o in tutti_oggetti(p):
				if o.guasto:
					opz.append({"id": "o%d" % tutti_oggetti(p).find(o), "testo": "Scarta il Malfunzionamento da " + o.nome})
			if robot.guasto:
				opz.append({"id": "r", "testo": "Scarta il Malfunzionamento dal Robot"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "s":
				ok = await usa_stanza(i, true)
			elif sc == "r":
				robot.guasto = false
			elif sc != null:
				tutti_oggetti(p)[int(str(sc).substr(1))].guasto = false
			else:
				ok = false
		"jury_rigging":
			var gialli = tutti_oggetti(p).filter(func(o): return o.get("mazzo", "") == "G")
			var op = []
			for o in gialli:
				op.append({"id": gialli.find(o), "testo": o.nome})
			var w = await scegli_opzione(i, "Quale Oggetto giallo scarti?", op, true)
			if w == null or not await paga(i, 1):
				ok = false
			else:
				scarta_oggetto(i, gialli[int(w)])
				var pescati = []
				for t in 3:
					var x = pesca_da("supporto")
					if x != null:
						pescati.append(x)
				if not pescati.is_empty():
					var op2 = []
					for e in pescati:
						op2.append({"id": pescati.find(e), "testo": e.nome + " - " + e.testo, "img": e.img})
					var k = int(await scegli_opzione(i, "Quale Equipaggiamento di supporto tieni?", op2))
					await ottieni_oggetto(i, pescati[k])
		"desperate_attack":
			var x = intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op_intrusi_stanza(p.pos)))
			if not await infliggi(x, 2, i):
				var a = null
				var m = armi(p).filter(func(o): return "mischia" in o.tratti and not o.guasto)
				if not m.is_empty():
					a = m[0]
				await corpo_a_corpo(i, x, a, {"scarta_oggetto": true})
		"obstinate":
			var opz = [{"id": "p", "testo": "Pesca %d carte" % (1 + p.ferite.size())}]
			if not p.ferite.is_empty() and not tutti_oggetti(p).is_empty():
				opz.append({"id": "f", "testo": "Scarta 1 Oggetto per scartare 1 Ferita grave"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "p":
				pesca(i, 1 + p.ferite.size())
			elif sc == "f":
				ok = await scarta_un_oggetto(i)
				if ok:
					await scarta_ferita(i)
			else:
				ok = false
		"vents":
			var op = op_stanze(func(z): return z != p.pos and not (stanze[z].def == "hibernatorium" and not hib_scoperto))
			var z = await scegli_opzione(i, "Condotti: in quale Stanza sbuchi?", op, true)
			if z == null or not await paga(i, 1):
				ok = false
			else:
				stanze[p.pos].sic = 0
				stanze[z].sic = 0
				info("%s striscia nei condotti..." % p.nome)
				var finto = {"id": -1, "t": "adulto", "st": p.pos, "co": "", "colpi": 0}
				var cc2 = pesca_da("attacchi")
				if cc2 != null:
					info("Nei condotti qualcosa attacca %s: %s." % [p.nome, cc2.nome], "pericolo")
					scarti.attacchi.append(cc2)
					intrusi.append(finto)
					if neo():
						await risolvi_attacco_neo(cc2.e3, finto, i)
					else:
						await risolvi_attacco(cc2.adulto, finto, i)
					intrusi.erase(finto)
				if p.stato == "attivo":
					p.pos = z
					info("%s sbuca in %s." % [p.nome, nome_stanza(z)])
					for x in intrusi_in(z):
						await attacco(x, i)
		"distraction":
			ok = await scarta_oggetto_o_gettone(i)
			if ok:
				ok = await azione_muovi(i, {"previeni": 99})
		"overmind":
			var sez = Mappa.sezione(p.pos)
			var op = []
			for x in intrusi:
				var dove: String = x.st if x.st != "" else x.co
				if x.st != "" and Mappa.sezione(x.st) == sez:
					op.append({"id": x.id, "testo": nome_x(x) + " in " + nome_stanza(x.st), "stanza": x.st})
			var xid = await scegli_opzione(i, "Mente superiore: quale Intruso sposti?", op, true)
			if xid == null or not await paga(i, 1):
				ok = false
			else:
				p.tessuti -= 1
				var x = intruso_da_id(xid)
				if x.get("tipo", "") == "Y":
					await respingi(x, i)
					return true
				var op2 = op_corridoi(x.st, func(k): return not porta_chiusa(k))
				var k = await scegli_opzione(i, "In quale Corridoio lo mandi?", op2, true)
				if k != null:
					x.st = ""
					x.co = k
					x.colpi = 0
					info("L'Intruso si ritira nel Corridoio.")
		"vivisection":
			var opz = []
			if not intrusi_in(p.pos).is_empty() and not p.armatura.guasto:
				opz.append({"id": "v", "testo": "%d Colpi e Corpo a corpo con il Braccio sonda" % p.get("tessuti", 0)})
			if p.armatura.guasto:
				opz.append({"id": "g", "testo": "Scarta il Malfunzionamento dal Braccio sonda"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "v":
				var x = intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op_intrusi_stanza(p.pos)))
				if not await infliggi(x, p.get("tessuti", 0), i):
					await corpo_a_corpo(i, x, p.armatura)
			elif sc == "g":
				p.armatura.guasto = false
			else:
				ok = false
		"field_experience":
			p.tessuti = p.get("tessuti", 0) + 1
			info("%s ha ora %d Tessuti." % [p.nome, p.tessuti])
		"uav_autodestruction":
			var sc = await scegli_opzione(i, c.nome, [{"id": "m", "testo": "Muovi l'UAV fino a 4 volte"}, {"id": "b", "testo": "Fai esplodere l'UAV (%s)" % nome_stanza(uav.pos)}], true)
			if sc == "m":
				await muovi_uav(i, 4)
			elif sc == "b":
				await esplosione_uav(i)
			else:
				ok = false
		"defense_systems":
			var opz = [{"id": "m", "testo": "Muovi l'UAV fino a 2 volte"}]
			if uav.pos in stanze_vicine(p.pos) and corridoi.has(Mappa.chiave_corr(p.pos, uav.pos)) and puo_attraversare(i, Mappa.chiave_corr(p.pos, uav.pos)):
				opz.append({"id": "v", "testo": "Raggiungi l'UAV senza tirare per il Rumore", "stanza": uav.pos})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "m":
				await muovi_uav(i, 2)
			elif sc == "v":
				await muovi(i, Mappa.chiave_corr(p.pos, uav.pos), {"no_rumore": true})
			else:
				ok = false
		"uav_exploration":
			var opz = [{"id": "m", "testo": "Muovi l'UAV fino a 2 volte"}]
			var ines = op_corridoi(uav.pos, func(k): return inesplorato(k) and not porta_chiusa(k) and not (corridoi[k].hib and not hib_scoperto))
			if not ines.is_empty():
				opz.append({"id": "e", "testo": "Esplora con l'UAV"})
			var sc = await scegli_opzione(i, c.nome, opz, true)
			if sc == "m":
				await muovi_uav(i, 2)
			elif sc == "e":
				var k = await scegli_opzione(i, "Attraverso quale Corridoio inesplorato vola l'UAV?", ines, true)
				if k == null:
					ok = false
				else:
					var nuova = await esplora(i, k, uav.pos, false, false, false)
					if nuova != "":
						uav.pos = nuova
						info("L'UAV esplora %s." % nome_stanza(nuova))
			else:
				ok = false
		"pickup_delivery":
			await ritiro_uav(i)
		"hold_position":
			pesca(i, 2)
		"one_by_one":
			var arma = armi(p).filter(func(a): return a.id == "sniper_rifle")[0]
			while munizioni_arma(p, arma) > 0:
				var op = op_corridoi(p.pos, func(k): return not porta_chiusa(k) and not intrusi_corr(k).is_empty())
				if op.is_empty():
					break
				op.append({"id": "basta", "testo": "Basta così"})
				var k = await scegli_opzione(i, "Uno alla volta: in quale Corridoio infliggi 1 Colpo?", op)
				if k == "basta" or k == null:
					break
				await colpi_corridoio(k, 1, i)
				var v = DADO_SPARO[rng.randi_range(0, 7)]
				dado.emit("sparo", v)
				if v is String:
					spendi_munizioni(p, arma)
					info("Il dado Sparo dà %s: si spende 1 Munizione." % ("un critico" if v == "C" else "[proiettili]"))
		"headshot":
			if not await paga(i, 1):
				ok = false
			else:
				var op = []
				for v in stanze_vicine(p.pos):
					op.append_array(op_intrusi_stanza(v))
				var x = intruso_da_id(await scegli_opzione(i, "Colpo alla testa: quale Intruso?", op))
				if not x.is_empty():
					info("%s colpisce alla testa: %s." % [p.nome, nome_x(x)], "uccisione")
					if x.t == "regina":
						await colpi_regina(0, true, i)
					else:
						rimuovi_intruso(x)
		"takeover":
			var opp = []
			for q in pg:
				if q.i != i and q.stato == "attivo" and q.get("connessione", false) and Mappa.sezione(q.pos) == Mappa.sezione(p.pos):
					opp.append({"id": q.i, "testo": q.nome})
			var j = await scegli_opzione(i, "Chi controlli?", opp, true)
			if j == null:
				ok = false
			else:
				await ordina_azione(i, int(j))
		"neural_connection":
			if await si_no(i, "Connessione neurale: fai uno Sparo o una Raffica?"):
				await spara_o_raffica(i)
			for j in altri_in_sezione(i):
				if await si_no(j, "%s: vuoi fare uno Sparo o una Raffica (ottieni un segnalino Connessione)?" % c.nome):
					if await spara_o_raffica(j):
						connetti(j)
		"slower_metabolism":
			if p.salute < 9 and await si_no(i, "Metabolismo rallentato: perdi 1 Salute per ottenere 2 Ossigeno?"):
				perdi_salute(i, 1)
				p.oss = mini(7, p.oss + 2)
			for j in altri_in_sezione(i):
				if pg[j].salute < 9 and await si_no(j, "%s: perdi 1 Salute per ottenere 2 Ossigeno (ottieni un segnalino Connessione)?" % c.nome):
					perdi_salute(j, 1)
					pg[j].oss = mini(7, pg[j].oss + 2)
					connetti(j)
		"adrenaline_boost":
			if p.oss > 0 and await si_no(i, "Scarica di adrenalina: spendi 1 Ossigeno per pescare 2 carte?"):
				perdi_ossigeno(i, 1)
				pesca(i, 2)
			for j in altri_in_sezione(i):
				if pg[j].oss > 0 and await si_no(j, "%s: spendi 1 Ossigeno per pescare 2 carte (ottieni un segnalino Connessione)?" % c.nome):
					perdi_ossigeno(j, 1)
					pesca(j, 2)
					connetti(j)
		"sprint":
			ok = await azione_muovi(i)
			if ok and p.stato == "attivo" and p.oss > 0 and not in_combattimento(i):
				if await si_no(i, "Scatto: perdere 1 Ossigeno per muoverti di nuovo?"):
					perdi_ossigeno(i, 1)
					await azione_muovi(i)
		"shoot_first":
			var lst = op_corridoi(p.pos, func(k): return puo_attraversare(i, k) and intrusi_corr(k).is_empty())
			var k = await scegli_opzione(i, "Attraverso quale Corridoio vuoto?", lst, true)
			if k == null:
				ok = false
			else:
				if not intrusi_in(p.pos).is_empty() and await si_no(i, "Sparare prima di muoverti?"):
					await azione_sparo(i)
				await muovi(i, k)
				if p.stato == "attivo" and not intrusi_in(p.pos).is_empty() and await si_no(i, "Sparare ora?"):
					await azione_sparo(i)
		"taking_aim":
			var s = await scegli_opzione(i, c.nome, [{"id": "s", "testo": "Sparo (ritiri il primo risultato)"}, {"id": "r", "testo": "Raffica"}], true)
			if s == "s":
				ok = await azione_sparo(i, true)
			elif s == "r":
				ok = await azione_raffica(i)
			else:
				ok = false
		"scouting":
			var s = await scegli_opzione(i, c.nome, [{"id": "c", "testo": "Muoviti con cautela in una stanza scoperta"}, {"id": "e", "testo": "Esplora un Corridoio inesplorato e cerca"}], true)
			if s == "c":
				ok = await azione_muovi(i, {"cauto": true}, func(k): return not inesplorato(k))
			elif s == "e":
				ok = await azione_muovi(i, {}, func(k): return inesplorato(k))
				if ok and p.stato == "attivo":
					await cerca(i, icone_oggetto(p.pos))
			else:
				ok = false
		"lets_go":
			var s = await scegli_opzione(i, c.nome, [{"id": "lander", "testo": "Sposta il Lander di 1 casella"}, {"id": "m", "testo": "Muoviti con un altro personaggio"}], true)
			if s == "lander" and lander == "volo":
				var d = await scegli_opzione(i, "In che direzione?", [{"id": -1, "testo": "Prima"}, {"id": 1, "testo": "Dopo"}])
				lander_round = clampi(lander_round + int(d), round + 1, ULTIMO_ROUND)
			elif s == "m":
				var opp = [{"id": -1, "testo": "Nessuno"}]
				for j in pg_in(p.pos):
					if j != i:
						opp.append({"id": j, "testo": pg[j].nome})
				var j = int(await scegli_opzione(i, "Con chi?", opp))
				ok = await azione_muovi(i, {"insieme": j})
			else:
				ok = false
		"field_surgery":
			ok = await paga(i, 1)
			if ok:
				var opp = []
				for j in pg_in(p.pos):
					if not pg[j].ferite.is_empty():
						opp.append({"id": j, "testo": pg[j].nome})
				var j = int(await scegli_opzione(i, "Chi operi?", opp))
				await scarta_ferita(j)
				if not togli_gettone(p, "K"):
					aggiungi_contaminazione(j, 1)
		"hippocratic_oath", "weak_spots":
			var x = intruso_da_id(await scegli_opzione(i, "Quale Intruso?", op_intrusi_stanza(p.pos)))
			await infliggi(x, 2 if c.id == "hippocratic_oath" else 1, i)
			if intrusi.has(x):
				var op = [{"id": "c", "testo": "Corpo a corpo"}]
				if armi(p).any(func(a): return arma_a_distanza_pronta(p, a)):
					op.push_front({"id": "s", "testo": "Sparo"})
				var s = await scegli_opzione(i, "Poi?", op)
				if s == "s":
					var a = await scegli_arma(i, "Con quale Arma?", func(z): return arma_a_distanza_pronta(p, z))
					if a != null:
						await sparo(i, a, x)
				else:
					await corpo_a_corpo(i, x)
		"first_aid":
			if "V" in icone_oggetto(p.pos) and await si_no(i, "Ottenere 1 segnalino Medikit (sì) o recuperare 1 Salute (no)?"):
				metti_gettone(i, "K")
			else:
				recupera_salute(i, 1)
		"combat_drugs":
			togli_gettone(p, "K")
			var opp = []
			for j in pg_in(p.pos):
				opp.append({"id": j, "testo": pg[j].nome})
			var j = int(await scegli_opzione(i, "Chi riceve le droghe?", opp))
			var manca: int = 3 - pg[j].mano.size()
			if manca > 0:
				pesca(j, manca)
		"explosives":
			var op = []
			if conta_gettoni(p, "G") > 0:
				for d in Mappa.DIREZIONI:
					var v = Mappa.vicina(p.pos, d)
					if v != "" and stanze.has(v) and not corridoi.has(Mappa.chiave_corr(p.pos, v)):
						op.append({"id": v, "testo": "Apri un Corridoio verso " + nome_stanza(v), "stanza": v})
			if "G" in icone_oggetto(p.pos):
				op.append({"id": "gr", "testo": "Ottieni 1 segnalino Granata"})
			var s = await scegli_opzione(i, c.nome, op, true)
			if s == null:
				ok = false
			elif s == "gr":
				metti_gettone(i, "G")
			else:
				togli_gettone(p, "G")
				piazza_corridoio(p.pos, s)
		"tactical_retreat":
			var a = await scegli_arma(i, "Spendi 1 Munizione da quale Arma?", func(z): return "distanza" in z.tratti and munizioni_arma(p, z) > 0 and "senza_munizioni" not in z.tratti)
			if a == null or not await paga(i, 1):
				ok = false
			else:
				spendi_munizioni(p, a)
				var opp = [{"id": -1, "testo": "Nessuno"}]
				for j in pg_in(p.pos):
					if j != i:
						opp.append({"id": j, "testo": pg[j].nome})
				var j = int(await scegli_opzione(i, "Porti con te qualcuno?", opp))
				ok = await azione_muovi(i, {"no_rumore": true, "previeni_tutti": true, "insieme": j}, func(k): return intrusi_corr(k).is_empty())
		"pyrotechnics":
			var op = []
			if stanze[p.pos].fuoco:
				op.append({"id": "f", "testo": "Scarta l'Incendio"})
			if conta_gettoni(p, "G") > 0:
				op.append({"id": "g", "testo": "Scarta 1 Granata: effetto Granata in un Corridoio"})
			var s = await scegli_opzione(i, c.nome, op, true)
			if s == "f":
				stanze[p.pos].fuoco = false
			elif s == "g":
				togli_gettone(p, "G")
				await granata(i, await scegli_opzione(i, "Quale Corridoio?", op_corridoi(p.pos, func(k): return not porta_chiusa(k))))
			else:
				ok = false
		"computer_skills", "computer_skills_c":
			var s = await scegli_opzione(i, c.nome, [{"id": "u", "testo": "Usa la stanza"}, {"id": "p", "testo": "Apri o chiudi una Porta qualsiasi"}], true)
			if s == "u":
				ok = await usa_stanza(i, true)
			elif s == "p":
				ok = await apri_chiudi(i, tutte_porte())
			else:
				ok = false
		"fast_reload":
			var a = await scegli_arma(i, "Quale Arma?", func(z): return "distanza" in z.tratti)
			if a == null:
				ok = false
			else:
				for j in a.gettoni.size():
					if a.gettoni[j] == null and a.slot[j] == "M" and togli_gettone(p, "M"):
						a.gettoni[j] = {"t": "M", "v": 2}
						info("%s ricarica %s." % [p.nome, a.nome])
						break
				if arma_a_distanza_pronta(p, a):
					if not intrusi_in(p.pos).is_empty():
						await azione_sparo(i)
					else:
						await azione_raffica(i)
		"continuous_fire":
			var n = carte_pagabili(p).size()
			var op = []
			for k in n + 1:
				op.append({"id": k, "testo": "%d carte (%d Colpi)" % [k, k]})
			var q = int(await scegli_opzione(i, "Quante carte scarti?", op))
			if q > 0 and await paga(i, q):
				var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(p.pos, func(z): return not porta_chiusa(z)))
				await colpi_corridoio(k, q, i)
			for a in armi(p):
				if a.id == "bf_gun" and arma_a_distanza_pronta(p, a) and await si_no(i, "Sparare una Raffica con il BF Gun?"):
					await azione_raffica(i)
					break
		"forcing_fire":
			var a = await scegli_arma(i, "Spendi 1 Munizione da quale Arma?", func(z): return arma_a_distanza_pronta(p, z) and "senza_munizioni" not in z.tratti)
			if a == null:
				ok = false
			else:
				spendi_munizioni(p, a)
				for x in intrusi_in(p.pos).duplicate():
					await respingi(x, i)
		"breakthrough":
			var lst = op_corridoi(p.pos, func(k): return not porta_chiusa(k))
			var k = await scegli_opzione(i, "Su quale Corridoio spari?", lst, true)
			if k == null:
				ok = false
			else:
				ok = await azione_raffica(i, false, k)
				if ok and p.stato == "attivo" and puo_attraversare(i, k) and await si_no(i, "Sfondare attraverso quel Corridoio?"):
					await muovi(i, k, {"previeni_tutti": true})
		"duck_and_cover":
			ok = await paga(i, 1)
			if ok:
				ok = await azione_muovi(i, {"previeni": 1})
		"move_quietly":
			ok = await azione_muovi(i, {"no_rumore": true}, func(k): return not inesplorato(k))
		"always_prepared":
			var s = await scegli_opzione(i, c.nome, [{"id": "u", "testo": "Usa la stanza (poi gli Intrusi ti attaccano)"}, {"id": "o", "testo": "Scarta 1 carta: pesca 2 Oggetti da un mazzo"}], true)
			if s == "u":
				ok = await usa_stanza(i)
				for x in intrusi_in(p.pos):
					await attacco(x, i)
			elif s == "o":
				ok = await paga(i, 1)
				if ok:
					var m = await scegli_opzione(i, "Quale mazzo?", [{"id": "R", "testo": "Rosso (militare)"}, {"id": "G", "testo": "Giallo (tecnico)"}, {"id": "V", "testo": "Verde (medico)"}])
					await cerca(i, m + m)
			else:
				ok = false
		_:
			info("Effetto non ancora disponibile.")
			ok = false
	if ok:
		p.scarti.append(c)
	else:
		p.mano.append(c)
	return ok

# ---------- Origini dell'Appaltatore ----------

func scarta_una_carta(i: int) -> void:
	var p: Dictionary = pg[i]
	var lst = carte_pagabili(p)
	if lst.is_empty():
		return
	await paga(i, 1)

func scarta_indici(i: int, lst: Array) -> void:
	var p: Dictionary = pg[i]
	var l = lst.duplicate()
	l.sort()
	l.reverse()
	for j in l:
		p.scarti.append(p.mano[j])
		p.mano.remove_at(j)

func scarta_un_oggetto(i: int) -> bool:
	var lst = tutti_oggetti(pg[i])
	if lst.is_empty():
		return false
	var op = []
	for o in lst:
		op.append({"id": lst.find(o), "testo": o.nome})
	var k = await scegli_opzione(i, "Quale Oggetto scarti?", op, true)
	if k == null:
		return false
	scarta_oggetto(i, lst[int(k)])
	return true

func scarta_oggetto_o_gettone(i: int) -> bool:
	var p: Dictionary = pg[i]
	var op = []
	var lst = tutti_oggetti(p)
	for o in lst:
		op.append({"id": "o%d" % lst.find(o), "testo": "Oggetto: " + o.nome})
	for j in 4:
		var g = p.cintura[j]
		if g != null:
			op.append({"id": "g%d" % j, "testo": "Segnalino: " + {"M": "Munizioni", "G": "Granata", "O": "Ossigeno", "K": "Medikit"}[g.t]})
	var k = await scegli_opzione(i, "Cosa scarti?", op, true)
	if k == null:
		return false
	if str(k).begins_with("o"):
		scarta_oggetto(i, lst[int(str(k).substr(1))])
	else:
		p.cintura[int(str(k).substr(1))] = null
	return true

func nome_estremo(z: String) -> String:
	return nome_stanza(z) if stanze.has(z) else "zona inesplorata"

func testo_esplorazione(e: Dictionary) -> String:
	var parti = []
	if e.rumore.size() > 0:
		parti.append("Rumore in %d Corridoi" % e.rumore.size())
	for t in e.stanza:
		parti.append({"guasto": "Malfunzionamento", "incendio": "Incendio"}.get(t, t))
	for t in e.ingresso:
		parti.append({"pericolo": "Pericolo", "silenzio": "Silenzio", "melma": "Melma", "rumore": "Rumore"}.get(t, str(t)))
	return ", ".join(parti) if not parti.is_empty() else "nessun effetto"

## usa una Stanza diversa dalla propria (Intranet, Codici trucco)
func usa_stanza_remota(i: int, filtro: Callable) -> bool:
	var p: Dictionary = pg[i]
	var vietate = ["hibernatorium", "escape_shuttle", "landing_zone", "nest", "surgery", "emergency"]
	var op = op_stanze(func(z): return z != p.pos and filtro.call(z) and not stanze[z].def in vietate and not stanze[z].guasto)
	var z = await scegli_opzione(i, "Quale Stanza usi a distanza?", op, true)
	if z == null:
		return false
	var prima: String = p.pos
	p.pos = z
	var ok = await usa_stanza(i)
	if p.pos == z:
		p.pos = prima
	return ok

# ---------- Squadra di supporto: UAV, Connessione ----------

## l'UAV vola fino a n volte in Stanze scoperte vicine (niente Rumore, gli Intrusi lo ignorano; non passa dalle Porte chiuse)
func muovi_uav(i: int, n: int) -> void:
	for t in n:
		var op = []
		for k in ordina_corridoi(corridoi_di(uav.pos)):
			var v = altro_capo(k, uav.pos)
			if stanze.has(v) and not porta_chiusa(k) and not inesplorato(k) and not (stanze[v].def == "hibernatorium" and not hib_scoperto):
				op.append({"id": v, "testo": "Verso " + nome_stanza(v) + Mappa.dove(uav.pos, v), "stanza": v})
		if op.is_empty():
			info("L'UAV non può muoversi da qui.")
			return
		op.append({"id": "basta", "testo": "Ferma l'UAV qui"})
		var v = await scegli_opzione(i, "Dove vola l'UAV? (movimento %d di %d)" % [t + 1, n], op)
		if v == null or v == "basta":
			return
		uav.pos = v
		info("L'UAV vola in %s." % nome_stanza(v))
		await pausa(0.2)

func esplosione_uav(i: int) -> void:
	var s: String = uav.pos
	info("L'UAV si autodistrugge in %s!" % nome_stanza(s), "pericolo")
	for k in corridoi_di(s):
		if corridoi[k].porta_slot and corridoi[k].porta != "distrutta":
			corridoi[k].porta = "distrutta"
	for x in intrusi.duplicate():
		if x.st == s or (x.co != "" and x.co in corridoi_di(s)):
			await infliggi(x, 1, i)
	for j in pg_in(s):
		perdi_salute(j, 3)
	metti_guasto(s)
	metti_fuoco(s)
	uav = {}

func ritiro_uav(i: int) -> void:
	var p: Dictionary = pg[i]
	var s: String = uav.pos
	match stanze[s].def:
		"nest":
			if not nido_distrutto and uova > 0:
				uova -= 1
				p.uova += 1
				info("L'UAV porta un Uovo a %s." % p.nome)
				if uova <= 0:
					nido_distrutto = true
					info("Il Nido è distrutto!", "uccisione")
		"landing_zone":
			var vuoto = p.cintura.find(null)
			if vuoto >= 0:
				var t = await scegli_opzione(i, "Quale segnalino porta l'UAV?", [{"id": "M", "testo": "Munizioni"}, {"id": "G", "testo": "Granata"}, {"id": "O", "testo": "Ossigeno"}, {"id": "K", "testo": "Medikit"}])
				p.cintura[vuoto] = {"t": t, "v": 2} if t == "M" else {"t": t}
		_:
			var icone = icone_oggetto(s)
			if icone != "":
				var op = []
				for m in icone:
					if not op.any(func(o): return o.id == m):
						op.append({"id": m, "testo": {"G": "Oggetto giallo", "R": "Oggetto rosso", "V": "Oggetto verde"}.get(m, m)})
				var m = await scegli_opzione(i, "Quale Oggetto porta l'UAV?", op)
				await cerca(i, str(m))
	uav.pos = p.pos
	info("L'UAV torna da %s." % p.nome)

func altri_in_sezione(i: int) -> Array:
	var l = []
	for j in ordine_turno():
		if j != i and pg[j].stato == "attivo" and Mappa.sezione(pg[j].pos) == Mappa.sezione(pg[i].pos):
			l.append(j)
	return l

func connetti(j: int) -> void:
	if not pg[j].get("connessione", false):
		pg[j].connessione = true
		info("%s ottiene un segnalino Connessione." % pg[j].nome)

func spara_o_raffica(i: int) -> bool:
	var p: Dictionary = pg[i]
	var op = []
	if not intrusi_in(p.pos).is_empty() and armi(p).any(func(a): return arma_a_distanza_pronta(p, a)):
		op.append({"id": "s", "testo": "Sparo"})
	if armi(p).any(func(a): return pronta_raffica(p, a)):
		op.append({"id": "r", "testo": "Raffica"})
	if op.is_empty():
		return false
	var c = await scegli_opzione(i, "Sparo o Raffica?", op, true)
	if c == "s":
		return await azione_sparo(i)
	if c == "r":
		return await azione_raffica(i)
	return false

## REAZIONE di Controllo: chi ha la carta può annullare l'azione di un Personaggio con il segnalino Connessione
func reazione_controllo(j: int) -> bool:
	if not pg[j].get("connessione", false):
		return false
	for q in pg:
		if q.i == j or q.stato != "attivo":
			continue
		for c in q.mano:
			if c.k == "azione" and c.get("reazione", "") == "annulla_azione":
				if await si_no(q.i, "%s (Connessione) sta per fare un'Azione: giochi la reazione di %s per annullarla?" % [pg[j].nome, c.nome]):
					q.mano.erase(c)
					q.scarti.append(c)
					info("%s annulla l'Azione di %s." % [q.nome, pg[j].nome])
					return true
				return false
	return false

## fa fare a j un Movimento, uno Sparo o una Raffica scelti da i (Comando, Controllo)
func ordina_azione(i: int, j: int) -> void:
	var a = await scegli_opzione(i, "Cosa deve fare %s?" % pg[j].nome, [{"id": "m", "testo": "Muoversi"}, {"id": "s", "testo": "Sparo"}, {"id": "r", "testo": "Raffica"}])
	match a:
		"m":
			if in_combattimento(j):
				info("Non si può ordinare un movimento che provoca attacchi.")
				return
			var k = await scegli_opzione(i, "Dove?", op_corridoi(pg[j].pos, func(z): return puo_attraversare(j, z) and intrusi_corr(z).is_empty()))
			if k != null:
				await muovi(j, k)
		"s":
			var arm = armi(pg[j]).filter(func(z): return arma_a_distanza_pronta(pg[j], z))
			if not arm.is_empty() and not intrusi_in(pg[j].pos).is_empty():
				var x = intruso_da_id(await scegli_opzione(i, "Bersaglio?", op_intrusi_stanza(pg[j].pos)))
				await sparo(j, arm[0], x)
		"r":
			var arm = armi(pg[j]).filter(func(z): return pronta_raffica(pg[j], z))
			if not arm.is_empty():
				var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(pg[j].pos, func(z): return not porta_chiusa(z)))
				await raffica(j, arm[0], k)

func esegui_comando(i: int, id: String) -> bool:
	var p: Dictionary = pg[i]
	match id:
		"fire_at_will", "stay_calm":
			var op = op_stanze(func(s): return s == p.pos or s in stanze_vicine(p.pos))
			var s = await scegli_opzione(i, "Su quale stanza dai il Comando?", op, true)
			if s == null:
				return false
			for j in pg_in(s):
				if j != i and pg[j].rango < p.rango and await reazione_comando(j):
					continue
				if id == "stay_calm":
					pesca(j, 1)
				else:
					var arm = armi(pg[j]).filter(func(a): return arma_a_distanza_pronta(pg[j], a))
					if arm.is_empty():
						continue
					var k = await scegli_opzione(i, "%s spara una Raffica in quale Corridoio?" % pg[j].nome, op_corridoi(s, func(z): return not porta_chiusa(z)))
					if k != null:
						await raffica(j, arm[0], k)
			return true
		"officer_channel", "chain_of_command":
			var lst = comando(i, id == "officer_channel")
			if lst.is_empty():
				info("Nessuno a cui dare un Comando.")
				return false
			var opp = []
			for j in lst:
				opp.append({"id": j, "testo": pg[j].nome})
			var j = await scegli_opzione(i, "A chi dai il Comando?", opp, true)
			if j == null:
				return false
			j = int(j)
			if await reazione_comando(j):
				return true
			var a = await scegli_opzione(i, "Cosa deve fare %s?" % pg[j].nome, [{"id": "m", "testo": "Muoversi"}, {"id": "s", "testo": "Sparo"}, {"id": "r", "testo": "Raffica"}])
			# chi comanda sceglie tutto: le scelte successive le fa il comandante
			var vero = pg[j].ia
			match a:
				"m":
					if in_combattimento(j):
						info("Non si può ordinare un movimento che provoca attacchi.")
						return true
					var k = await scegli_opzione(i, "Dove?", op_corridoi(pg[j].pos, func(z): return puo_attraversare(j, z) and intrusi_corr(z).is_empty()))
					if k != null:
						await muovi(j, k)
				"s":
					var arm = armi(pg[j]).filter(func(z): return arma_a_distanza_pronta(pg[j], z))
					if not arm.is_empty() and not intrusi_in(pg[j].pos).is_empty():
						var x = intruso_da_id(await scegli_opzione(i, "Bersaglio?", op_intrusi_stanza(pg[j].pos)))
						await sparo(j, arm[0], x)
				"r":
					var arm = armi(pg[j]).filter(func(z): return arma_a_distanza_pronta(pg[j], z))
					if not arm.is_empty():
						var k = await scegli_opzione(i, "Quale Corridoio?", op_corridoi(pg[j].pos, func(z): return not porta_chiusa(z)))
						await raffica(j, arm[0], k)
			return true
	return false

# =====================================================================
#  Eventi
# =====================================================================

func evento(c: Dictionary) -> void:
	if neo():
		await evento_neo(c)
		return
	if sang():
		await evento_sang(c)
		return
	info("EVENTO: %s" % c.nome, "evento")
	carta.emit(c.img, "Evento")
	await pausa(0.5)
	await movimento_evento(c.mov, c.stanze)
	await effetto_evento(c.ep)
	await effetto_evento(c.es)

func corridoi_inesplorati() -> Array:
	return ordina_corridoi(corridoi.keys().filter(func(k): return inesplorato(k) and not (corridoi[k].hib and not hib_scoperto)))

func adiacenti_a_pg(k: String) -> bool:
	for s in Mappa.estremi(k):
		if not pg_in(s).is_empty():
			return true
	return false

func effetto_evento(e: String) -> void:
	match e:
		"droni_rumore_adiacenti":
			for k in ordina_corridoi(corridoi.keys()):
				if corridoi[k].seg and adiacenti_a_pg(k):
					await piazza_intruso("drone", k, true)
		"pericolo_senza_sicurezza":
			for i in ordine_turno():
				if pg[i].stato == "attivo" and not sicura(pg[i].pos):
					await pericolo(i)
		"larve_nido":
			for s in stanze:
				if stanze[s].def == "nest":
					await piazza_intruso("larva", s, false)
			for k in corridoi_inesplorati():
				if adiacenti_a_pg(k):
					await piazza_intruso("larva", k, true)
		"risolvi_rumori_inesplorati":
			for k in corridoi_inesplorati():
				if corridoi[k].seg:
					await risolvi_rumore(k)
		"regine_in_sacca":
			if regina_viva:
				while not pile.regina.is_empty():
					aggiungi_in_sacca("regina")
				info("Tutti i segnalini Regina entrano nella sacca.")
		"rumore_inesplorati":
			for k in corridoi_inesplorati():
				if intrusi_corr(k).is_empty():
					corridoi[k].seg = true
		"risolvi_rumori_adiacenti":
			for k in ordina_corridoi(corridoi.keys()):
				if corridoi[k].seg and adiacenti_a_pg(k):
					await risolvi_rumore(k)
		"tiro_rumore_tutti":
			for i in ordine_turno():
				await tiro_rumore(i)
		"panico":
			for i in ordine_turno():
				var p: Dictionary = pg[i]
				var vicino = in_combattimento(i) or corridoi_di(p.pos).any(func(k): return not intrusi_corr(k).is_empty())
				if not vicino:
					continue
				var op = [{"id": "o", "testo": "Perdi 1 Ossigeno"}]
				if not carte_pagabili(p).is_empty():
					op.append({"id": "c", "testo": "Scarta 1 carta Azione"})
				var s = await scegli_opzione(i, "Panico!", op)
				if s == "c":
					await paga(i, 1)
				else:
					perdi_ossigeno(i, 1)
		"fuori_dal_guscio":
			for i in ordine_turno():
				var p: Dictionary = pg[i]
				if p.larva:
					aggiungi_contaminazione(i, 1)
					p.scarti.append_array(p.mano)
					p.mano = []
					p.mazzo.append_array(p.scarti)
					p.scarti = []
					mescola(p.mazzo)
					await schiusa(i)
				else:
					pesca(i, 4)
					await procedura_infezione(i)
					p.scarti.append_array(p.mano)
					p.mano = []
		"rimescola_eventi":
			mazzi.eventi.append_array(scarti.eventi)
			scarti.eventi = []
			mescola(mazzi.eventi)
		"togli_sicurezza":
			for s in stanze:
				if stanze[s].sic > 0:
					stanze[s].sic -= 1
		"droni_nido":
			for s in stanze:
				if stanze[s].def == "nest":
					await piazza_intruso("drone", s, false)
					await piazza_intruso("drone", s, false)
			for k in corridoi_inesplorati():
				if "C" in sezioni_corr(k):
					await piazza_intruso("drone", k, true)
		"zona_atterraggio_esplode":
			metti_fuoco(Mappa.ATTERRAGGIO)
			metti_guasto(Mappa.ATTERRAGGIO)
		"guasto_supporto":
			for k in supporto:
				supporto[k] = false
			for s in stanze:
				if stanze[s].def.begins_with("lsc"):
					metti_guasto(s)
		"incendio_devastante":
			var accesi = stanze.keys().filter(func(s): return stanze[s].fuoco)
			for s in accesi:
				metti_guasto(s)
			for s in accesi:
				var cs = corridoi_di(s).filter(func(k): return stanze.has(altro_capo(k, s)) and not porta_chiusa(k))
				if cs.is_empty():
					continue
				var minv = 99
				for k in cs:
					minv = mini(minv, corridoi[k].rumore)
				for k in cs:
					if corridoi[k].rumore == minv:
						metti_fuoco(altro_capo(k, s))
		"generatori":
			for s in stanze:
				if stanze[s].def.begins_with("lsc"):
					var sez: String = stanze[s].def.substr(4, 1).to_upper()
					if supporto_attivo(sez):
						metti_fuoco(s)
					else:
						metti_guasto(s)
		"proteggi_regina":
			var q = regina_in_gioco()
			if not q.is_empty():
				var dove: String = q.st if q.st != "" else q.co
				await piazza_intruso("drone", dove, q.co != "", false)
				await piazza_intruso("drone", dove, q.co != "", false)
			else:
				aggiungi_in_sacca("drone")
				aggiungi_in_sacca("drone")
		"rivolta_robot":
			robot.guasto = true
			metti_guasto(robot.pos)
			for j in pg_in(robot.pos):
				perdi_salute(j, 2)
		"guasto_computer":
			for s in stanze:
				if ha_computer(s):
					metti_guasto(s)
		"reattore":
			var attiva = false
			for s in stanze:
				if stanze[s].def in ["cooling", "reactor"] and stanze[s].guasto:
					attiva = true
			if attiva and not auto_rimossa and auto_round < 0:
				auto_round = round + 5
				info("Il reattore impazzisce: AUTODISTRUZIONE al round %d!" % auto_round, "morte")
			for s in stanze:
				if stanze[s].def in ["cooling", "reactor"]:
					metti_guasto(s)
		"soffio_fuoco":
			var accesi = stanze.keys().filter(func(s): return stanze[s].fuoco)
			for s in accesi:
				for v in stanze_vicine(s):
					var k = Mappa.chiave_corr(s, v)
					if supporto_attivo(Mappa.sezione(v)) and not porta_chiusa(k):
						metti_fuoco(v)
		"danni":
			for s in stanze:
				if not intrusi_in(s).is_empty():
					metti_guasto(s)
		"cortocircuito":
			for s in stanze:
				if stanze[s].guasto and supporto_attivo(Mappa.sezione(s)):
					metti_fuoco(s)
		"nessuna_uscita":
			for k in corridoi_di(Mappa.ATTERRAGGIO):
				if not corridoi[k].rinf:
					for n in 4:
						await piazza_intruso("adulto", k, true)

# =====================================================================
#  Procedure
# =====================================================================

func procedura_infezione(i: int) -> void:
	var p: Dictionary = pg[i]
	for c in p.mano:
		if c.k == "contam" and c.infetta and not p.larva:
			p.larva = true
			info("La scansione rivela che %s è infetto!" % p.nome, "morte")
	var cs = p.mano.filter(func(c): return c.k == "contam")
	for c in cs:
		p.mano.erase(c)
		p.scarti.append(c)

func schiusa(i: int) -> void:
	var p: Dictionary = pg[i]
	pesca(i, 4)
	var ha = p.mano.any(func(c): return c.k == "contam")
	if ha:
		var s: String = p.pos
		muori(i, "quando la Larva esce dal suo petto")
		await piazza_intruso("adulto", s, false)
	else:
		info("%s resiste alla Larva... per ora." % p.nome)
		p.scarti.append_array(p.mano)
		p.mano = []

# =====================================================================
#  Condizioni di vittoria
# =====================================================================

func tutte_stanze_sezione(t: String) -> bool:
	# tutte le stanze di tipo t (A/B/C) devono essere scoperte
	return pile_stanze[t].is_empty()

func via_rinforzata() -> bool:
	var meta = ""
	for s in stanze:
		if stanze[s].def == "lsc_c":
			meta = s
	if meta == "":
		return false
	var visti = {Mappa.ATTERRAGGIO: true}
	var coda = [Mappa.ATTERRAGGIO]
	while not coda.is_empty():
		var s: String = coda.pop_front()
		if s == meta:
			return true
		for k in corridoi_di(s):
			if corridoi[k].rinf:
				var o = altro_capo(k, s)
				if stanze.has(o) and not visti.has(o):
					visti[o] = true
					coda.append(o)
	return false

func cond(c: String) -> bool:
	match c:
		"regina_morta":
			return not regina_viva and not distrutta or (distrutta and false)
		"struttura_intatta":
			return not distrutta
		"uova_fuori2":
			return uova_fuori >= 2
		"uovo_fuori":
			return uova_fuori >= 1
		"ibernatorio_attivo":
			return hib_attivo
		"reattore_spento":
			return reattore_spento
		"stanze_A":
			return tutte_stanze_sezione("A")
		"stanze_B":
			return tutte_stanze_sezione("B")
		"stanze_C":
			return tutte_stanze_sezione("C")
		"robot_reattore":
			return robot_in_reattore_mai
		"robot_nel_reattore":
			return stanze.has(robot.pos) and stanze[robot.pos].def == "reactor"
		"dati_fuori":
			return dati_fuori >= 1
		"dati_lander":
			return dati_fuori_lander >= 1
		"no_inesplorati_A":
			return not corridoi.keys().any(func(k): return inesplorato(k) and "A" in sezioni_corr(k))
		"via_rinforzata":
			return via_rinforzata()
		"nido_distrutto":
			return nido_distrutto
		"supporto_tutto_on":
			return not supporto_rimosso and supporto.A and supporto.B and supporto.C
	return false

func condizione_compito(c: Dictionary) -> bool:
	if c.id == "eradication":
		return not regina_viva and not distrutta
	for x in c.cond:
		if not cond(x):
			return false
	return true

func sopravvive(i: int, vivi: Array) -> bool:
	return i in vivi

func condizione_obiettivo(i: int, o: Dictionary, vivi: Array) -> bool:
	var p: Dictionary = pg[i]
	var unico = vivi.size() == 1 and vivi[0] == i
	match o.cond:
		"compito":
			var ok_c: bool = compiti.all(func(c): return condizione_compito(c))
			if compito_xyr and o.get("id", "") == "official_order":
				ok_c = ok_c and pg.any(func(q): return q.fuga in ["lander", "navetta"] and q.armatura != null and str(q.armatura.get("id", "")).begins_with("xyr_"))
			return ok_c
		"no_compito":
			return not compiti.all(func(c): return condizione_compito(c))
		"unico":
			return unico
		"regina_morta":
			return not regina_viva
		"nido_distrutto":
			return nido_distrutto
		"nessuno_lander":
			return not pg.any(func(q): return q.fuga == "lander")
		"dati_supporto_off":
			return p.dati and (supporto_rimosso or not (supporto.A or supporto.B or supporto.C))
		"preferiti":
			var basso = -1
			var alto = -1
			for q in pg:
				if basso < 0 or q.rango < pg[basso].rango:
					basso = q.i
				if alto < 0 or q.rango > pg[alto].rango:
					alto = q.i
			var opz1: bool = basso != i and (basso in vivi)
			var opz2: bool = alto != i and not (alto in vivi)
			if i == basso:
				return opz2
			if i == alto:
				return opz1
			return opz1 or opz2
		"giocatore_1", "giocatore_2", "giocatore_3", "giocatore_4", "giocatore_5":
			var n = int(o.cond.substr(10))
			if p.numero == n:
				return unico
			for q in pg:
				if q.numero == n:
					return not (q.i in vivi) or unico
			return unico
		"unico_dati":
			var con = vivi.filter(func(j): return pg[j].dati)
			return p.dati and con.size() == 1
		"fuggiti_contam3":
			var tot = 0
			for q in pg:
				if q.fuga in ["lander", "navetta"]:
					tot += q.contam_fuori
			return tot >= 3
		"uovo":
			return p.uova > 0
	return false
