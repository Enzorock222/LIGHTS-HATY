# Architettura

## Idea chiave: programmazione astratta

Lo show **non memorizza valori DMX**. Memorizza, per ogni faro e in ogni istante, uno **stato astratto**:

| Attributo | Significato |
|---|---|
| `intensity` | 0…1 |
| `color` | RGB 0…1 |
| `pan`, `tilt` | 0…1 sull'escursione del faro (0.5 = centro) |
| `strobe` | 0 = spento, 0…1 = velocità |
| `zoom` | 0…1 |

Il **renderer DMX** (`LightsCore/DMXRenderer.swift`) traduce questo stato nei canali reali di ciascun profilo:

- **RGB / RGBW / RGBA / RGBWA**: estrae bianco e ambra dal colore e manda il resto su R, G e B;
- **CMY** (spot professionali): sintesi sottrattiva;
- **ruota colori**: sceglie lo slot di colore più vicino;
- **solo bianco / bianco variabile**: luminanza e temperatura colore;
- **senza dimmer**: l'intensità scala i canali colore;
- **senza canale strobo**: lo strobo è emulato sul dimmer;
- **pan/tilt** a 16 bit (canale coarse + fine).

Per questo la **rimappatura** è semplice e sicura: si cambia il profilo del faro, la programmazione resta identica e il renderer produce i canali giusti per il nuovo hardware.

## Moduli

```
LightsCore     nessuna dipendenza (anche Linux)
  Color          RGB, HSV, palette
  Fixture        ChannelKind, ChannelDefinition, FixtureMode, FixtureProfile, FixtureCapabilities
  FixtureLibrary profili integrati + profili utente/OFL (salvati in ~/Library/Application Support/LightsHaty/Fixtures)
  Show           PatchedFixture, FixtureGroup, Track, Clip, CueMarker, BeatGrid, Show (file .lightshow in JSON)
  Effects        FixtureState, Effect (12 tipi) e ShowEvaluator (stato di tutti i fari all'istante t)
  DMXRenderer    stati → universi DMX (512 canali)
  Remapper       Patcher (indirizzamento), sostituzione rapida, rimappatura su inventario con punteggio
  OFLImporter    import dal formato Open Fixture Library

LightsAudio
  FFT            FFT radix-2 in Swift puro
  AudioAnalyzer  BPM, battiti, primi battiti di battuta, sezioni ed energia, accenti, forma d'onda
  AutoProgrammer analisi → tracce e clip

LightsOutput
  UDPSocket      socket POSIX
  Protocols      pacchetti Art-Net (ArtDmx, ArtPoll), sACN E1.31, Enttec Pro
  Outputs        uscite + DMXOutputEngine (invio a 40 Hz su un thread dedicato)

LightsOSC
  OSC            codifica/decodifica OSC 1.0 (messaggi e bundle)
  QLab           ShowCommand (comandi /haty/...), OSCServer, QLabClient

LightsHatyApp  (solo macOS, SwiftUI)
  AppModel       stato dell'app, motore di riproduzione (timer 40 Hz), audio (AVFoundation), file, OSC
  Viste          timeline, palco 2D, inspector, patch, libreria/OFL, audio, rimappatura, uscite, QLab
```

## Ciclo di riproduzione

A ogni tick (40 al secondo):

1. il tempo viene letto dal lettore audio, oppure dall'orologio interno se l'audio lo suona QLab;
2. `ShowEvaluator.evaluate(show, t)` combina le tracce nell'ordine in cui compaiono: ogni clip attivo applica il suo effetto con il peso della dissolvenza;
3. il master viene applicato;
4. `DMXRenderer.render` produce gli universi;
5. `DMXOutputEngine` li invia a tutte le uscite attive;
6. la vista del palco disegna gli stessi stati: **ciò che vedi è ciò che esce**.

## Effetti e tempo musicale

Gli effetti ragionano in **battiti** (`periodBeats`). La `BeatGrid` converte i secondi in battiti usando i battiti rilevati dall'analisi, quindi segue anche le piccole variazioni di tempo di un brano suonato dal vivo.

Lo `spread` sfasa i fari di un gruppo nell'ordine del gruppo. L'auto-programmazione ordina i gruppi da sinistra a destra, così le onde e i chase "camminano" sul palco.

## Analisi audio (`AudioAnalyzer`)

1. Sottocampionamento a circa 22 kHz e STFT (finestra di 1024 campioni, salto di 512, finestra di Hann).
2. **Spectral flux** con compressione logaritmica, cioè la curva degli attacchi; poi la media locale viene sottratta e il risultato normalizzato.
3. **Tempo**: autocorrelazione della curva tra 70 e 180 BPM, con armoniche e un peso log-gaussiano centrato su 120 BPM.
4. **Beat tracking** con programmazione dinamica (Ellis 2007): ogni battito cade su un attacco e la distanza tra battiti resta vicina al periodo stimato.
5. **BPM finale** per regressione lineare sui battiti.
6. **Primi battiti di battuta**: la fase con più energia nelle frequenze basse.
7. **Sezioni**: energia per frasi di 4 battute, normalizzata sui percentili, divisa in tre livelli (calmo, medio, alto); le frasi consecutive dello stesso livello vengono unite.
8. **Accenti**: picchi della curva degli attacchi sopra media + 2,5 deviazioni standard.

## Rimappatura (`Remapper`)

- `replaceProfile`: tutti i fari del profilo A diventano B e gli indirizzi vengono riassegnati.
- `remap(show, inventory)`: i fari dello show vengono ordinati per esigenza (prima movimento, poi colore, poi strobo). A ognuno viene assegnato il faro disponibile con la compatibilità più alta: si perde punteggio per movimento mancante, colori approssimati, strobo emulato e così via. Il risultato include punteggio e avvisi per ogni faro, prima che tu applichi la rimappatura.

## File `.lightshow`

JSON leggibile: contiene fari, gruppi, tracce, marcatori, griglia ritmica e percorso del brano. Include anche i **profili usati**, così lo show si apre su un altro Mac anche se la sua libreria non contiene quei fari.

## Test

```bash
swift test
```

I test coprono rendering e conversioni colore, chase, griglia ritmica, rimappatura, import da file OFL reali, pacchetti Art-Net/sACN/Enttec, OSC (anche su un socket reale) e rilevamento del tempo su tracce sintetiche a 96, 120, 128 e 140 BPM. La CI li esegue su Linux e su macOS a ogni push.
