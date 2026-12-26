# Integrazione con QLab

Lights Haty si integra con QLab tramite **OSC** (Open Sound Control).

Lo schema consigliato è: **QLab gestisce la scaletta e l'audio, Lights Haty esegue le luci**. Quando parte una cue di QLab, QLab invia un comando OSC a Lights Haty, che avvia lo show giusto in sincronia.

## Segui QLab (il modo più semplice, consigliato)

Lights Haty si collega da solo a QLab e guarda quali cue stanno suonando: **non servono Network Cue,
patch o porte**, e funziona anche quando il firewall del Mac blocca i messaggi in arrivo.

1. In QLab: Settings → Network → **OSC Access**. La porta di ascolto resta **53000**. Se hai messo un
   passcode, scrivilo in Lights Haty nel campo **Passcode OSC** (riquadro "Invio comandi").
2. In Lights Haty: pagina **QLab / OSC e scaletta** → accendi **Segui QLab**. Deve comparire
   la spunta verde "Collegato a QLab".
3. In QLab dai alla **cue audio** (o al Group) di ogni brano **lo stesso nome del brano** sulla timeline
   di Lights Haty (maiuscole, accenti e spazi doppi non contano; va bene anche "01 MADRE MADRE.wav").
4. Premi GO in QLab: il brano parte, a tempo con QLab. Quando la cue finisce o la fermi, si accende
   l'intermezzo. Una cue chiamata come l'intermezzo (es. "INTERMEZZO") lo accende subito.

## 1. Avviare il server OSC in Lights Haty

Sezione **QLab / OSC e scaletta** → porta (predefinita `7700`) → **Avvia**.
In alto a destra trovi l'IP di questo Mac: ti serve se QLab gira su un computer diverso.

## 2. Configurare QLab 5

1. *Workspace Settings → Network* → aggiungi una **destinazione** di tipo **OSC**:
   - nome: `Lights Haty`
   - indirizzo: `127.0.0.1` se è lo stesso Mac, altrimenti l'IP mostrato da Lights Haty
   - porta: `7700`
2. In scaletta crea una **Network Cue** con destinazione `Lights Haty` e messaggio:

   ```
   /haty/play "Nome dello show"
   ```

3. Metti la Network Cue e la Audio Cue del brano **nello stesso Group Cue** in modalità "avvia tutte insieme", così partono nello stesso istante.
4. In Lights Haty, nella sezione **Audio**, disattiva *"Riproduci l'audio da questo Mac"*: suona QLab, Lights Haty segue il tempo.

> In QLab 4 la procedura è la stessa: *Settings → Network → Patch* e poi la Network Cue di tipo "OSC message".

## Serata con più brani (consigliato)

Metti tutti i brani nella timeline di **un solo show** (vedi la guida, sezione 4a). In QLab, per ogni brano:

1. Group Cue con la Audio Cue e una Network Cue con il messaggio `/haty/play "NOME DEL BRANO"`, cioè lo stesso nome del blocco sulla timeline.
2. Per gli spazi tra i brani: Network Cue `/haty/play "INTERMEZZO"`. Non è obbligatoria, perché a fine brano l'intermezzo si accende già da solo.

## Se non comunica

- Nel **Registro OSC** deve comparire una riga con **←** quando premi GO in QLab. Le righe con → sono i comandi che Lights Haty manda a QLab.
- In QLab → *Settings → Network → OSC Access* la **OSC Listening Port** deve essere **53000**, diversa dalla porta di Lights Haty (7700). Se sono uguali, Lights Haty ora lo segnala in arancione.
- Il patch può essere **UDP o TCP**, con indirizzo `127.0.0.1` o `localhost`. Lascia vuoto il passcode del patch.

## 3. Scaletta

Per richiamare show diversi con `/haty/play "nome"`, aggiungili alla **Scaletta** (sezione QLab / OSC). Il nome dello show è quello salvato nel file e si può modificare nella scaletta. Lo show viene caricato e avviato dall'inizio.

## Comandi disponibili

| Indirizzo | Argomenti | Effetto |
|---|---|---|
| `/haty/play` | `"nome"` (facoltativo) | Avvia dall'inizio; con il nome carica quello show dalla scaletta |
| `/haty/resume` | — | Riprende dalla posizione attuale |
| `/haty/pause` | — | Pausa |
| `/haty/stop` | — | Stop e ritorno all'inizio |
| `/haty/go` | — | Salta al prossimo marcatore e avvia |
| `/haty/cue` | `"nome"` oppure numero | Salta a un marcatore (anche `/haty/cue/ritornello`) |
| `/haty/seek` | secondi | Sposta il cursore |
| `/haty/sync` | secondi | Allinea il tempo: corregge solo se lo scarto supera 40 ms |
| `/haty/blackout` | `1` / `0` | Blackout attivo / disattivo |
| `/haty/master` | `0…1` | Master generale |
| `/haty/list/go` | `"lista"` (facoltativo) | Cue list: GO (prossima cue). Senza nome usa la prima lista |
| `/haty/list/back` | `"lista"` (facoltativo) | Cue list: torna alla cue precedente |
| `/haty/list/cue` | `"lista"` (facoltativo) e numero | Cue list: salta alla cue con quel numero, es. `/haty/list/cue "Intro" 5` |
| `/haty/list/release` | `"lista"` (facoltativo) | Cue list: rilascia (torna la timeline) |
| `/haty/list/releaseall` | — | Rilascia tutte le cue list |

Gli stessi comandi funzionano da Bitfocus Companion (Stream Deck), TouchOSC, console luci con OSC o script.

## Timecode MTC (sincronizzazione più solida)

Con il timecode Lights Haty segue QLab fotogramma per fotogramma: parte, si ferma e salta insieme a QLab.

1. Sul Mac apri **Configurazione MIDI Audio** → menu *Finestra* → **Mostra Studio MIDI**. Fai doppio clic su **Driver IAC** e spunta **"Il dispositivo è online"**: è un cavo MIDI virtuale interno al Mac.
2. In QLab: *Workspace Settings → MIDI* → assegna **IAC Driver Bus 1** a una MIDI Patch.
3. Nel **Group Cue** del brano aggiungi una **Timecode Cue** (tipo **MTC**, 25 fps) con quella patch, che parte insieme alla Audio Cue.
4. In Lights Haty, sezione **QLab / OSC**, riquadro *Timecode MTC*: scegli **Driver IAC Bus 1** e premi **Avvia**. Il timecode ricevuto compare in verde.
5. Se la Timecode Cue di QLab parte da un orario diverso da 00:00:00:00 (es. 01:00:00:00), scrivilo in **"Inizio del brano al timecode"**.

Se QLab e Lights Haty sono su due Mac diversi, il timecode passa da un'interfaccia MIDI oppure da una sessione **Rete MIDI** (sempre in Studio MIDI).

## Comandi verso QLab

Dalla stessa sezione Lights Haty può inviare a QLab (porta 53000) i comandi **GO** e **Stop**. Se in QLab è impostato un passcode OSC, inseriscilo nel campo apposito.

## Precisione della sincronizzazione

- Con `/haty/play` inviato nello stesso Group Cue dell'audio, lo scarto è quello della rete locale: pochi millisecondi.
- Per i brani lunghi o per la massima precisione, si può aggiungere in QLab una seconda Network Cue che invia `/haty/sync <secondi>` nei punti chiave.
- Con il **timecode MTC** (vedi sopra) la sincronizzazione è continua, anche se in QLab metti in pausa o salti.
- La **roadmap** prevede anche il timecode **LTC** (audio) per gli impianti da tour.
