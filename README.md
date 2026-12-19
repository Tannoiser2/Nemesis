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
