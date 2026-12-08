# VM ClearCheck: restyling grafico (0.5.1)

Data: 2026-12-08. Stato: approvato da Mike (anteprime chiaro/scuro in chat, 2026-12-08).

## Perche'
L'interfaccia attuale e' tutta "notte" e risulta pesante. Mike vuole un aspetto moderno stile Windows 11 prima di
provare l'app sul PC di test. Punto di partenza: il prompt e le anteprime di Gemini, corretti dove mostravano dati
inventati.

## Decisioni
- **Tema che segue Windows** (`prefers-color-scheme`): chiaro e scuro, stesso accento ciano. Lo scuro e' un
  blu-grigio piu' leggero di oggi (#111a2b / schede #1a2539), il chiaro e' grigio-azzurro (#eef3f8 / schede bianche,
  accento #07759c, scurito per il contrasto AA). Tutti i colori passano da variabili CSS.
- **Barra in alto** semitrasparente (blur), icona in un riquadro arrotondato, titolo con sottotitolo
  "Controllo e ottimizzazione del PC", a destra la pillola della licenza con pallino di stato.
- **Menu a pulsanti uniti** (segmented control); la voce della sezione aperta ha `aria-current="page"` e sfondo accento.
- **Layout a due colonne** (300px + resto, una colonna sotto 860px) su benvenuto, misura, colloquio e piano:
  a sinistra la scheda dell'assistente Mike (immagine, etichetta "ASSISTENTE VIRTUALE / Mike", fumetto che cambia
  frase per passo, riepilogo del PC); a destra la scheda principale.
- **Riepilogo del PC solo con dati veri**: prima della misura "da misurare"; dopo, i valori della misura
  (memoria totale e usata, spazio libero, tempo di avvio, punteggio). Niente nomi di processore o sistema: il motore
  non li misura.
- **Colloquio**: passi numerati collegati (fatti con spunta, attuale evidenziato, futuri attenuati), risposte come
  schede con indicatore a sinistra e stato scelto evidenziato in modo leggibile, "Indietro" a sinistra e "Avanti" a
  destra.
- **Misuro il PC**: anello animato piu' grande con il tempo trascorso vero al centro, le quattro aree controllate
  (Sistema e memoria, Dischi, Avvio, Rete) come elenco statico senza stati inventati, consigli che si alternano.
  Nessuna percentuale o stato per area inventato. La barra di avanzamento stimata gia' esistente resta (sottile).
- **"Si'" diventa "Sì"** nell'interfaccia (non nel motore, che resta ASCII).
- **Immagini piu' leggere**: avatar al massimo 600px di larghezza, icona 256px.
- **Stesso stile su tutte le altre schermate** (piano, risultato, report, Strumenti/home tecnico, moduli, Storico,
  Sblocca di piu', aggiornamenti): schede, tabelle, tessere, bottoni.

## Vincoli
- Nessun attributo `style` (CSP e test), niente `innerHTML`; restano gli id `#modalita`, `#licenza`, `#menu`,
  `#avviso-licenza`, `#schermo`, `role="status"`, `svg.radar`, `.attesa-frase`, `aria-pressed` sulle risposte.
- Animazioni disattivate con `prefers-reduced-motion`.
- Il funzionamento non cambia; tutti i test restano verdi.

## Non obiettivi
- Nessun selettore manuale del tema, nessuna barra del titolo personalizzata, nessun dato non misurato.
