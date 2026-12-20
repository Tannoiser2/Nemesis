# Nemesis: Retaliation - versione digitale

Versione digitale in Godot 4.7 di **Nemesis: Retaliation** (Awaken Realms, Adam Kwapiński) per la ludoteca di Tannoiser2.

## Cosa c'è
- Struttura con le **tessere originali** di stanze e corridoi (dal modulo TTS), griglia esagonale esatta del regolamento: 9 colonne × 5 righe, Sezioni A, B e C, Ibernatorio e Zona d'atterraggio.
- Regolamento completo del gioco base: azioni, carte Azione dei 6 personaggi, movimento ed esplorazione, Rumore e Pericolo, sacca degli Intrusi, attacchi, Sparo/Raffica/Corpo a corpo, Regina e Nido, incendi e malfunzionamenti, ossigeno, ferite gravi, contaminazioni e infezione, Robot, Lander e antiaereo, autodistruzione, obiettivi e compiti, fine partita con le procedure di Infezione e Schiusa.
- Tutte le carte tradotte in italiano (eventi, attacchi, oggetti, equipaggiamento di supporto, ferite, Regina, esplorazione, obiettivi, compiti, robot, carte Azione).
- Modalità **semicooperativa** (obiettivi segreti) e **cooperativa/solitario** con l'AutoDoc.
- Personaggi del computer per i posti non occupati.
- Mappa 2D con pan, zoom e rotazione anche col tocco (iPad).

## Da fare
- Multiplayer online su Firebase e partita da smartphone con QR code.
- Vista 3D della Struttura generata in Godot.
- Espansioni del modulo (Carnomorph, Chytrids, Nightstalkers, Neoflesh, Sangrevores, Insider, Xyrians, personaggi Aftermath).

## Struttura
- `scripts/regole.gd` motore e stato; `effetti.gd` carte, oggetti, stanze ed eventi; `gioco.gd` round e azioni; `ia.gd` personaggi del computer.
- `scripts/main.gd` interfaccia, `vista_mappa.gd` disegno della Struttura.
- `tools/dati/*.json` testi delle carte; `tools/costruisci_dati.py` genera `dati/carte.json` e le immagini.

## Prove
- `godot --headless -s tests/sim.gd -- partite=20` partite automatiche.
- `tools/foto.sh tavolo 1600x1000 foto.png turni=30` screenshot.
- `python3 tools/controlla_glifi.py` controllo dei caratteri dei font.

La pubblicazione parte solo a mano (Actions → Pubblica) o con un commit che contiene `[pubblica]`.

## Partita online e telefoni
- Nella scelta della squadra ogni personaggio può essere «Giocatore qui», «Computer» o «Telefono / online».
- Se c'è almeno un personaggio «Telefono / online», il tavolo apre una stanza su Firebase (radice `nemesis`, progetto condiviso della ludoteca) e mostra un QR code (pulsante STANZA in alto).
- Dal telefono (`telefono.html?s=CODICE`, pagina leggera in HTML/JS) si sceglie il personaggio e si decide tutto: carte in mano, azioni, scelte; la mappa resta sulla TV.
- Da casa si apre `index.html?s=CODICE`: il gioco intero che mostra la mappa e decide solo per il proprio personaggio.
- Prove senza Firebase: aggiungere `&rete=locale` (schede dello stesso browser).

## Vista 3D
- Pulsante «Vista 3D» in alto: la Struttura generata dallo stato della partita (`scripts/vista3d.gd`).
- Stanze esagonali con la tessera originale come pavimento e pareti che riprendono l'illustrazione della tessera, listelli luminosi del colore della Sezione; corridoi a tunnel con la tessera originale, valore di Rumore e Porte (modello del modulo TTS): chiusa, aperta (sollevata), distrutta (a terra).
- Intrusi con i modelli 3D del modulo (`assets/modelli`), personaggi come sagome ferme sul tavolo; incendi con luce tremolante, guasti, segnalini Sicurezza e Rumore, uova nel Nido, Robot.
- Comandi: un dito o tasto sinistro sposta, due dita pizzicano, ruotano e inclinano; rotella per lo zoom, tasto destro (o Maiusc) per ruotare e inclinare. Toccare stanze e corridoi per scegliere.

## Espansioni
- **Squadra di supporto**: Operatrice UAV (con il drone), Tiratore scelto, Esperta di biopotenziamento (segnalini Connessione).
- **Origini del Contractor**: al posto del Consulente si può scegliere Capitano, Pilota, Esploratrice, Meccanico, Soldato, Scienziato, Sentinella, Hacker, Cavia, Addetto alle pulizie, Sopravvissuta o Xenobiologa, ciascuno con arma, oggetto e 5 carte propri (le altre 5 carte del Contractor restano).

## Culto Neoflesh (espansione)

Nella schermata iniziale si sceglie la razza degli Intrusi: **Base** o **Culto Neoflesh**.
I Neoflesh hanno quattro tipi di Adulti con abilità proprie (Squartatore, Mina strisciante, Corazzato, Sputafuoco),
i Guizzanti al posto delle Larve (portano i Corpi al Cervello madre), i Cultisti che si annidano nelle Stanze con Computer
e rendono più forti gli Eventi, e il Cervello madre che cresce con i Corpi assorbiti. Mazzi Eventi, Attacchi, Esplorazione
e Salute della Regina propri, tutti tradotti. Il codice è in `scripts/neoflesh.gd`, i dati in `tools/dati/neoflesh.json`.

Nota: «Risolvi un Rumore in ogni Corridoio inesplorato» si applica ai Corridoi inesplorati che hanno già un segnalino Rumore
(come nel gioco base); le scorte della Zona d'atterraggio con i Neoflesh sono 6 segnalini per tipo.

## Carte in italiano

`tools/traduci_carte.py` ricompone tutte le carte e le tessere Stanza originali con il testo italiano
(cartelle `assets/carte_it` e `assets/stanze_it`); il gioco usa la versione italiana quando esiste e nell'esportazione
lascia fuori gli originali tradotti. `tools/genera_ui.py` disegna cornici, icone delle azioni e pareti 3D.

## Xyrian (espansione)

Si attivano nella schermata iniziale con «+ Xyrian» e si combinano con gli Intrusi base o con i Neoflesh.
Terza fazione imprevedibile: Tracce nelle Stanze, segnalino Xyrian nella sacca, Fase Xyrian prima della carta Evento
con le carte Attivazione, Status (Intrappolato, Segnato, Avvelenato), Oggetti Xyrian (armature), Alleanza,
3 Esplorazioni e 1 Evento Xyrian nei mazzi. Codice in `scripts/xyriani.gd`, dati in `tools/dati/xyrian.json`.
Interpretazioni: l'«Attacco Xyrian» contro gli Intrusi è un colpo critico; «sposta il Lander in su» lo anticipa di un round.

## Personaggi del computer (IA)
- **Fortino nella Zona d'atterraggio**: segnalini Sicurezza sempre al massimo (gli Eventi colpiscono chi non ne ha), carte Sicurezza per mettere 2 segnalini o **rinforzare i corridoi** (Rumore 0: niente irruzioni), porte chiuse, raffiche nei corridoi, cintura ricaricata (ossigeno prima di tutto), riparazioni dell'arma e della Zona d'atterraggio, si spara alla Regina invece di scappare.
- **Il Lander arriva prima**: le carte che spostano il Lander (Catena di comando, carte dell'Ufficiale, Pilotaggio) lo anticipano di un round ciascuna. Prima di salire si ripuliscono i corridoi attorno, perché un Intruso nella Zona d'atterraggio fa scendere tutti.
- **Lavori di squadra stabili**: Antiaereo, Supporto vitale A, Incendi, Ibernatorio e compiti vanno al personaggio più vicino e restano suoi; in cooperativa si allontana uno solo alla volta, non si va a cercare stanze nella Sezione C e non si decolla con i Compiti incompiuti finché c'è tempo.
- **Percorsi pesati sul rischio**: Intrusi nei corridoi (attacchi di opportunità), stanze con Intrusi o Incendi, Rumori.
- **Pianificazione** (`scegli_azione`): ogni azione candidata viene giocata su copie della partita (mazzi, sacca e Antiaereo rimescolati: l'IA non sbircia) fino alla fine del round successivo, con gli stessi semi per tutte le alternative; si cambia la scelta euristica solo se un'alternativa è migliore oltre due errori standard. Tempo per decisione: `budget_ms` (800 ms).
- Obiettivo segreto: lo sceglie solo quando uno dei due è già raggiunto, altrimenti a fine partita (come da regolamento).
- Prove: `godot --headless -s tests/sim.gd -- partite=1000 np=3 modo=semi` (euristica), `pianifica=1 budget=400` (con pianificazione), `compiti=1` (cooperativa facile), `x_nome=valore` per i parametri di prova (vedi `opz` in `ia.gd`).
