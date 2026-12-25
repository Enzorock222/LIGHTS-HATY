# Guida d'uso

All'avvio si apre uno **show dimostrativo**: 6 PAR RGBW e 4 teste mobili, già programmati. Premi la **barra spaziatrice** per vederlo sul palco 2D.

## 1. Fari: Patch e gruppi

- **Aggiungi fari**: cerca il profilo, scegli il modo DMX (il numero di canali impostato sul faro) e la quantità. Il programma assegna il primo indirizzo libero e crea un gruppo con i fari aggiunti.
- **Modificare un faro**: selezionalo nella tabella; a destra puoi cambiare nome, modo, universo e indirizzo.
- **Indirizza automaticamente**: riassegna tutti gli indirizzi in sequenza, senza sovrapposizioni e senza spezzare un faro tra due universi. Le sovrapposizioni vengono segnalate in arancione.
- **Gruppi**: seleziona più fari e premi *Crea gruppo dalla selezione*. L'ordine del gruppo (da sinistra a destra sul palco) è quello in cui scorrono chase e onde.
- **Posizione sul palco**: trascina i fari nella vista 2D.

## 2. Libreria fari

- **Profili generici** integrati: dimmer, PAR RGB/RGBW/RGBWA+UV, barre LED, strobo, bianco variabile, teste mobili spot, wash e beam, spot CMY.
- **Open Fixture Library**: scegli il produttore, poi il modello, e premi *Scarica e importa*. Serve una connessione Internet; il profilo resta salvato sul Mac.
- **Importa file**: accetta i file JSON dell'OFL (anche scaricati a mano da open-fixture-library.org) e i profili esportati da Lights Haty.

## 3. Audio e programmazione automatica

1. **Importa brano** (WAV, AIFF, MP3, M4A). L'analisi rileva BPM, battiti, sezioni (calmo, medio, alto) e accenti.
2. Controlla il BPM: se serve, correggilo a mano o con **Tap tempo**.
3. Scegli **palette** ed **energia**, poi decidi se usare strobo, movimento e marcatori.
4. **Genera programmazione automatica**: crea le tracce "Auto · …" divise per ruolo:
   - *Colore* (PAR e barre): respiro nelle parti calme, pulse e chase nelle parti medie, alternanze sul beat nelle parti energiche;
   - *Teste mobili*: luce più movimento (sweep e cerchi a tempo);
   - *Dimmer*: pulse sui battiti;
   - *Accenti*: flash bianco sui "drop" e strobo sui colpi più forti.
5. Ritocca quello che vuoi. Se rigeneri, vengono sostituite solo le tracce "Auto · …": le tue tracce restano.

## 4. Timeline e palco

- **Righello** (in alto): clicca o trascina per spostare il cursore. Le linee gialle sono i **marcatori**.
- **Tracce**: ognuna agisce su un gruppo di fari, oppure su tutti. Le tracce più in basso hanno la precedenza su quelle più in alto.
- **Clip**: clicca per selezionarlo, trascina per spostarlo (con *Aggancia ai battiti* si allinea alla griglia). **Trascina il bordo sinistro o destro** per accorciarlo o allungarlo: il puntatore diventa ↔ quando sei sul bordo. **Taglia** (forbici) divide in due, nel punto del cursore rosso, il clip selezionato.
- **Inspector** (a destra): effetto, colori, intensità, periodo in battiti, sfasamento tra fari, ampiezza del movimento, tempi e dissolvenze.
- **Effetto al cursore**: aggiunge un clip di 2 battute alla traccia selezionata.
- **Marcatore**: crea un punto con nome, richiamabile da QLab (`/haty/cue "nome"`) o con **GO**.
- **Scorciatoie**: barra spaziatrice = play/pausa · ⌘. = stop · ⌘↩ = GO · ⇧⌘B = blackout · ⌘S = salva.

## 4a. Serata con più brani

Una sola timeline può contenere **tutta la scaletta**: ogni brano è un blocco colorato nella corsia **Brani**, sotto il righello.

- **Brano → Brani da file audio…**: scegli uno o più file; vengono messi in fila, ognuno con la sua durata, analisi e BPM. **Brano vuoto** crea un blocco di 3 minuti senza audio.
- **Sposta** un brano trascinandolo: le luci, i marcatori e i battiti che contiene si spostano con lui. **Trascina i bordi** per accorciarlo o allungarlo.
- Clic su un brano: nell'Inspector ne cambi **nome**, tempi, file audio e l'**intermezzo** che lo segue.
- **Nome = nome della cue di QLab**. La Network Cue manda `/haty/play "NOME DEL BRANO"` e Lights Haty parte dall'inizio di quel brano (maiuscole, accenti e spazi non contano).
- **Intermezzo**: a fine brano le luci passano da sole al look dell'intermezzo (colore, intensità, dissolvenza, fari coinvolti), finché QLab non avvia il brano successivo. Da QLab si richiama anche con `/haty/play "INTERMEZZO"` (il nome si cambia nell'Inspector del brano).
- **Programmazione automatica**: si fa un brano alla volta. Clicca il brano sulla timeline, poi in *Audio e auto-programmazione* premi *Genera*: cambia solo quel brano.
- Uno show vecchio con un solo brano si trasforma con **Brano → Trasforma lo show attuale nel primo brano**.

## 4b. Stage e location

Nella sezione **Stage e location** componi il palco e vedi come rende la programmazione luci nel posto dove suonerai.

- **Location**: club, teatro, palco festival, angolo di un vicolo, chiosco sul mare, festa in spiaggia, piazza, terrazza (rooftop), giardino/matrimonio, chiesa. Ogni location ha un ambiente 3D stilizzato e misure di partenza.
- **Misure** (in metri): larghezza, profondità, altezza del palco e altezza dell'americana. Pianta e 3D si adattano subito.
- **Musicisti e strumenti**: cantante, chitarrista, bassista, batterista, tastierista, violinista e altri, senza limite di numero. Poi batteria, tastiera, piano, ampli, aste microfono, monitor, casse PA, consolle DJ, pedane, ledwall, macchina del fumo e altro. *Template band* inserisce una formazione rock completa.
- **Luci**: scegli un tipo pronto (PAR LED, wash frontale, controluce/rim light, PAR 64 a incandescenza, Fresnel, sagomatore, strobo, blinder, barra LED, tubo LED, lampadina da festone, teste mobili spot/wash/beam, laser). Con *Dalla libreria* puoi usare qualsiasi faro importato da Open Fixture Library (migliaia di modelli di tutte le marche). Ogni faro viene patchato in automatico su un indirizzo libero.
- **Pianta**: trascina oggetti e fari per posizionarli; la griglia è di 1 metro. Nell'inspector imposti nome, rotazione, colore, forma del faro, montaggio (americana, a terra, su stativo) e puntamento (centro palco, giù, pubblico, fondale, su).
- **3D**: le inquadrature *Pubblico, Regia, Dall'alto, Laterale, Dal palco* mostrano i fasci animati in tempo reale durante la riproduzione. La stessa vista c'è anche sotto la timeline (3D / Pianta / 2D).

## 4c. Palette e cue list (funzioni da console)

Nella sezione **Palette e cue list** lavori come su una console professionale, accanto alla timeline.

- **Palette**: look con un nome (*Intensità*, *Colore*, *Posizione*, *Beam* o *Completa*). Una palette si usa in tante cue: se la modifichi, cambiano tutte. Con **Registra dal palco** memorizza i valori attuali di ogni faro: è utile per le posizioni delle teste mobili, perché ognuna punta nel suo punto.
- **Cue list**: una sequenza di cue (quadri luce). Ogni cue ha:
  - un numero (anche decimale, es. 2.5);
  - un nome;
  - la **dissolvenza**, il **ritardo** e l'**avvio**: con GO, *follow* (subito dopo la precedente) oppure automatico dopo un'attesa;
  - una o più righe: a quali fari si applica (tutti, un gruppo o un faro), quali palette, quali valori (intensità, colore, posizione, zoom, strobo) e, se vuoi, un **effetto**.
- **Tracking** (attivo di default): i valori restano finché una cue successiva non li cambia, come nei teatri. Senza tracking ogni cue contiene solo quello che c'è scritto.
- **GO** (⌘G), **Back**, **Rilascia**, **Livello** della lista e **Loop**. Con **Registra dal palco** crei una cue da quello che si vede ora.
- Le cue list stanno **sopra la timeline**: dove una cue imposta un faro, vince la cue. Rilasciando la lista torna la timeline.

## 4d. Effetti avanzati e pixel mapping

Nell'inspector di un clip (o in una riga di cue) scegli:

- **Shape avanzato**: un'onda (sinusoide, triangolo, quadra, dente di sega, impulso, casuale) applicata a intensità, colore, pan, tilt, cerchio, otto o zoom. Si regolano:
  - ampiezza e centro;
  - **sfasamento** tra i fari (0 = tutti insieme, 1 = un giro completo);
  - **verso**;
  - **ali** (parti speculari), **gruppi** (il disegno si ripete ogni N fari) e **blocchi** (N fari vicini si muovono insieme).
- **Pixel mapping**: un disegno (arcobaleno, sfumatura, barre, linea che corre, onda, cerchi, plasma, fuoco, scintille) proiettato sulla **pianta dello stage**. Ogni faro prende il colore del punto in cui si trova. Le **barre e i tubi a pixel** (es. *Barra LED pixel 8 celle*, *Tubo LED pixel 16 celle* o i profili GDTF con celle) ricevono un colore diverso per ogni cella.

## 4e. Fari professionali: GDTF e MVR

- **GDTF**: il formato ufficiale con cui i produttori pubblicano i fari (gdtf-share.com, oltre 10.000 modelli). Vai in **Libreria fari → Importa GDTF / file**: vengono letti modi DMX, canali a 16 bit, ruote colori con i colori reali, shutter e strobo, celle pixel ed escursione pan/tilt.
- **MVR**: la scena completa esportata da Vectorworks, grandMA3, Capture e simili. Vai in **Patch e gruppi → Importa MVR** (oppure menu *File*): arrivano fari, profili GDTF, indirizzi DMX e posizioni sul palco, e per ogni modello viene creato un gruppo.

## 5. Uscite DMX

| Uscita | Quando usarla |
|---|---|
| **Art-Net** | Nodi DMX di rete, console e fari con ingresso Ethernet. IP vuoto = broadcast. L'universo 1 dello show corrisponde all'universo Art-Net 0 (offset −1). |
| **sACN** | Lo standard ESTA, molto diffuso nei teatri. IP vuoto = multicast. |
| **Enttec DMX USB Pro** (e compatibili) | Un universo via USB, collegamento diretto ai fari. |
| **Open DMX / FTDI** | Interfacce USB economiche. Sperimentale: per gli show si consiglia una "Pro" o un nodo di rete. |

Per mandare universi diversi a nodi di rete diversi, attiva **Solo universi** sull'uscita e scegli l'intervallo (es. il nodo A riceve gli universi 1–2, il nodo B il 3–4).

Premi **Applica** dopo ogni modifica. Il **monitor DMX** mostra i 512 canali dell'universo scelto.

## 6. Rimappatura in una nuova location

- **Sostituzione rapida**: per ogni tipo di faro dello show scegli il faro che lo sostituisce, poi premi *Sostituisci*.
- **Inventario**: elenca i fari disponibili (tipo, modo, quantità), poi premi *Calcola rimappatura*. Per ogni faro vedi a cosa viene abbinato, con la compatibilità in percentuale e gli avvisi (ad esempio "perde il movimento pan/tilt" o "colori approssimati dalla ruota colori"). Premi *Applica allo show* per confermare.
- Puoi sempre **ripristinare lo show precedente**.
- Dopo la rimappatura, controlla la **Patch** e imposta sui fari reali gli indirizzi indicati.

## 7. File

- **⌘S** salva lo show in un file `.lightshow`. Il file contiene anche i profili dei fari usati, quindi si apre su qualsiasi Mac con Lights Haty.
- Il brano audio non viene copiato nel file. Se sposti lo show su un altro Mac, porta anche il file audio e reimportalo dalla sezione Audio.

### Backup e recupero

- Ogni minuto l'app salva una **copia automatica** dello show aperto. Se si chiude male (crash, Mac spento), alla riapertura propone di **ripristinarla**.
- A ogni salvataggio la versione precedente del file va in una **cartella di backup** (le ultime 30). Per aprirla: menu *File → Apri cartella dei backup*.
