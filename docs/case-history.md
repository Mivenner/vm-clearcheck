# VM ClearCheck — Case history

Casi reali raccolti durante lo sviluppo e le prove su PC Windows veri, tra il 9 e il 10 dicembre 2026. Ogni caso è ricostruito dai rapporti generati dall'app stessa e dai file di prova conservati: niente numeri inventati, solo fatti verificabili. I casi che riguardano PC di terzi sono anonimizzati.

Il filo conduttore è il metodo di lavoro del progetto: **nessuna versione viene promossa a «Latest» senza una prova completa superata su un PC Windows vero, riavvio incluso**. La CI verde non sostituisce quella prova. I casi qui sotto mostrano perché.

---

## Caso 1 — L'indirizzo IP statico che spariva (prove 0.5.3 → 0.5.6)

**Situazione.** Il PC di prova principale ha una configurazione di rete manuale: indirizzo IP statico pubblico, gateway e DNS impostati a mano. È la configurazione più delicata da gestire quando un'app propone gli azzeramenti di rete (reset Winsock e TCP/IP): se dopo l'azzeramento l'indirizzo manuale non viene ripristinato, il PC resta fuori rete.

**Cosa è successo.** Tre prove consecutive hanno fallito, ogni volta per una causa diversa:

1. **Prima prova (0.5.3, 9 dicembre).** Dopo il reset TCP/IP l'indirizzo IP manuale non è stato ripristinato e il PC è rimasto senza il suo indirizzo. Nello stesso giro sono emersi altri due difetti: l'azione «scheda-energia» falliva per un parametro passato in forma sbagliata, e il rapporto mostrava identificativi tecnici interni invece di restare leggibile. La versione è stata bloccata: non promossa.
2. **Seconda prova (0.5.4, 9 dicembre).** La correzione introdotta (fotografia della configurazione manuale prima dell'azzeramento, riapplicazione e verifica) sembrava funzionare, ma la verifica leggeva lo stato di rete «in funzione» prima del riavvio e concludeva «indirizzo manuale già presente e verificato», saltando la riapplicazione. Dopo il riavvio il PC si è ritrovato con un indirizzo automatico di emergenza (APIPA 169.254) e l'indirizzo statico ha dovuto essere reinserito a mano. Il rapporto della sessione mostra esattamente quella frase: è la prova scritta del difetto.
3. **Terza prova (0.5.5, 10 dicembre).** Due difetti concatenati, diversi dai precedenti:
   - la riapplicazione aggiungeva indirizzo e gateway senza rimuovere prima la rotta predefinita esistente: Windows rifiutava con l'errore «Instance DefaultGateway already exists» e l'indirizzo restava assente. L'app, come progettato, ha dichiarato l'errore in chiaro indicando i valori da reinserire a mano;
   - la verifica del reset TCP/IP risultava «fatta con avviso» ma elencava solo gateway e DNS, senza l'indirizzo IP: la fotografia scattata dopo il primo fallimento non conteneva più l'indirizzo, e la verifica passava su quella fotografia degradata.

**Diagnosi.** In tutti e tre i casi la diagnosi è partita dai rapporti HTML generati dall'app sul PC vero (sessioni del 9 e 10 dicembre), confrontando cosa l'app dichiarava di aver fatto con lo stato reale della scheda di rete dopo il riavvio. Ogni rapporto ha fornito la frase o l'errore esatto da cui risalire alla causa nel codice.

**Correzione (0.5.6).**

- Rimozione preventiva delle rotte predefinite esistenti prima di riscrivere indirizzo e gateway — nella riapplicazione immediata, nella verifica post-riavvio e nell'annullamento da Storico.
- Verifica rafforzata: quando ci si aspetta un gateway, la verifica esige anche un indirizzo valido presente, non solo gateway e DNS.
- Fusione delle fotografie di tutti gli azzeramenti della sessione, così che una fotografia degradata non possa cancellare l'indirizzo IP per il controllo dopo il riavvio.
- Riapplicazione incondizionata dopo ogni reset: mai più la scorciatoia «già presente» basata sullo stato prima del riavvio.
- Nuovi test automatici che riproducono i tre scenari, incluso il caso «gateway già presente» simulato.

**Esito.** La riprova decisiva della 0.5.6 sullo stesso PC, con riavvio, è stata superata il 10 dicembre 2026: riapplicazione e verifica con l'indirizzo IP elencato per entrambi gli azzeramenti e verifica post-riavvio positiva. Solo a quel punto la 0.5.6 è stata promossa a Latest. Le versioni 0.5.1–0.5.5 restano marcate Pre-release e non sono mai state promosse.

**Lezione.** Tre difetti diversi sullo stesso percorso critico, nessuno intercettato dalla CI: tutti trovati dalla prova su PC vero. È la ragione per cui la promozione di una versione richiede sempre quella prova, e per cui il segnale decisivo è «l'indirizzo è presente ed elencato», non «nessun errore segnalato».

---

## Caso 2 — Il PC cliente che sembrava un effetto dell'app (e invece era compromesso)

**Situazione.** Un PC cliente assistito da remoto mostrava problemi di rete dopo una sessione di assistenza con VM ClearCheck. La prima ipotesi da verificare era la più scomoda: che fosse stata l'app a causare il problema.

**Cosa è successo.** L'analisi delle prove raccolte sul PC (elenco delle operazioni pianificate e dei file coinvolti) ha mostrato un quadro diverso: due operazioni pianificate anomale, una che azzerava periodicamente le impostazioni proxy e una che rilanciava ogni 3 minuti un componente di un noto portafoglio di criptovalute, ma da una cartella utente anomala e con un file di programma sostituito. La firma digitale dell'eseguibile principale risultava valida, ma il componente effettivamente eseguito non era quello genuino: è il profilo di una campagna nota che distribuisce una copia contraffatta di quel portafoglio con un RAT (strumento di accesso remoto) incorporato. Le date dei file mostravano che la compromissione risaliva a settimane prima della sessione di assistenza.

**Diagnosi.** Il metodo è stato: prima le prove in sola lettura, poi le conclusioni. Controllo del percorso reale dei file eseguiti (non solo del nome), delle operazioni pianificate e dei loro meccanismi di persistenza, delle date di creazione. La firma valida dell'eseguibile principale non è stata considerata una prova di legittimità: conta cosa viene eseguito davvero e da dove.

**Esito.** La compromissione è stata riconosciuta come preesistente e non un effetto dell'app. Le due operazioni pianificate sono state disabilitate; le azioni successive indicate al proprietario del PC sono state: isolamento dalla rete, revoca delle sessioni e rotazione delle credenziali da un dispositivo pulito (posta, banca, servizi pubblici digitali), e reinstallazione pulita di Windows. Il caso non ha bloccato la promozione della 0.5.6, perché le prove escludevano un legame con l'app.

**Lezione.** Davanti a un PC con sintomi strani, la diagnosi deve distinguere con prove una compromissione preesistente da un effetto dello strumento usato. Da questo caso è nata anche una miglioria del prodotto: dal 0.6.0 il rapporto nomina le operazioni pianificate sospette (nome, percorso, eseguibile) invece di limitarsi a contarle, così chi legge il rapporto vede subito cosa guardare.

---

## Caso 3 — Il falso allarme: l'app segnalava sé stessa

**Situazione.** Sul PC di prova principale, la prova rapida di rete segnalava a ogni sessione un «problema grave: 1» tra le operazioni pianificate sospette.

**Cosa è successo.** L'elenco delle operazioni pianificate del PC ha identificato l'operazione segnalata: era la misura post-riavvio della stessa VM ClearCheck. L'euristica di rilevamento cerca operazioni non Microsoft che lanciano PowerShell nascosto con bypass della policy di esecuzione — esattamente il profilo dell'operazione di misura dopo il riavvio dell'app. Le altre operazioni del PC (una ventina) risultavano ordinarie: il PC era pulito e non andava disabilitato nulla.

**Diagnosi.** Confronto diretto tra l'operazione segnalata e il meccanismo dell'app: percorso, nome e script eseguito coincidevano con il motore installato di VM ClearCheck.

**Correzione.** L'euristica ora esclude l'operazione propria solo quando percorso, nome e script coincidono con il motore installato: un'imitazione con lo stesso nome ma un percorso diverso resta segnalata. La correzione è entrata nella 0.5.6 con test dedicati.

**Esito.** Dalla 0.5.6 la prova rapida non segnala più l'operazione dell'app, e la segnalazione resta attiva per le operazioni davvero sospette.

**Lezione.** Uno strumento di diagnosi non deve gridare «al lupo» contro sé stesso: ogni falso allarme abitua chi lo usa a ignorare quelli veri.

---

## Caso 4 — La scheda di rete che Windows spegneva per risparmiare energia

**Situazione.** Tra le azioni proposte dall'app c'è «Non spegnere le schede di rete per risparmiare energia»: Windows può spegnere la scheda di rete per risparmio energetico, causando disconnessioni difficili da spiegare.

**Cosa è successo.** Nella prima prova su PC vero (9 dicembre) l'azione falliva per un parametro passato in forma sbagliata. Corretto il difetto, restava da capire quale fosse la fonte affidabile per decidere se la scheda ha il risparmio energetico attivo: la lettura più ovvia poteva risultare «disattivata» anche quando l'impostazione di sistema era attiva.

**Diagnosi.** Verifica sul PC vero delle due fonti disponibili: la fonte che conta è l'impostazione di sistema (WMI), ed è quella che il motore usa per decidere se l'azione entra nel piano. In caso di discordanza tra le letture, la scheda non va riavviata inutilmente.

**Esito.** Nella riprova del 10 dicembre l'azione è risultata «fatta» sul PC vero: prima prova superata. L'azione entra nel piano solo quando il risparmio energetico della scheda è attivo e il PC non è etichettato come aziendale.

**Lezione.** Anche un'azione semplice va validata sul PC vero: la documentazione dei comandi non sempre coincide con il comportamento reale, e scegliere la fonte di verità sbagliata produce piani sbagliati.

---

## Il metodo, in sintesi

- **Prova su PC vero prima della promozione**, riavvio incluso. Le versioni che non la superano restano Pre-release.
- **Prima il recupero, poi la diagnosi**: quando qualcosa si rompe, l'app dichiara l'errore in chiaro con i valori da reinserire, e solo dopo si cerca la causa alla radice.
- **Rapporti che dicono la verità**: ogni sessione produce un rapporto con cosa è stato fatto, cosa è fallito e come annullarlo. I rapporti sono la materia prima di questi case history.
- **Correzioni con test**: ogni difetto trovato sul PC vero diventa un test automatico, così non può tornare in silenzio.

*VM ClearCheck è software libero con licenza MIT. Sito: <https://mivenner.github.io/vm-clearcheck-sito/> — Repository: <https://github.com/Mivenner/vm-clearcheck>*
