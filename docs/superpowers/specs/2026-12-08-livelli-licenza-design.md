# VM ClearCheck: tre livelli (Gratis, Casa, Tecnico)

Data: 2026-12-08
Stato: approvato da Mike (2026-12-08). Prezzo Casa 29,90 € su indicazione di Mike (prezzo medio in Italia per un utente normale).

## 1. Perche'

Mike vuole che VM ClearCheck si paghi da sola, con costi e rischi minimi, senza fondare subito una societa'.
L'incasso deve coprire almeno gli abbonamenti di lavoro (assistente AI, firma del codice) e lasciare qualcosa da
reinvestire. Il pubblico e' "un po' tutti": la persona di casa con un piccolo costo e il tecnico che ci lavora.

## 2. Obiettivi, non obiettivi, anti-obiettivi

Obiettivi:
1. Tre livelli chiari: **Gratis**, **Casa** (pagamento una volta sola), **Tecnico** (abbonamento annuale).
2. Riutilizzare il sistema di licenze che esiste gia' (file `.lic` firmato Ed25519, verifica offline).
3. Vendere tramite un negozio online che fa da "venditore" (merchant of record): incassa, gestisce l'IVA europea
   e le fatture al cliente. Mike riceve i soldi al netto della commissione.
4. Dentro l'app: si vede cosa sblocca ogni livello, un bottone porta al negozio, la licenza si importa con un clic.

Non obiettivi (per ora):
- Nessun server di vm technology, nessun account utente, nessun accesso con password.
- Consegna automatica della licenza: all'inizio Mike la emette a mano (vedi sezione 6).
- Abbonamenti mensili gestiti dentro l'app.

Anti-obiettivi (se succede, e' un fallimento anche se funziona):
- Attivazione online obbligatoria, controlli anti-copia invasivi, telemetria: tradiscono la privacy promessa nel
  README e la politica di SignPath.
- Una versione Gratis "rotta" o piena di pubblicita': deve restare utile da sola, e' la vetrina.
- Codice chiuso: il progetto resta MIT e tutto il codice resta pubblico.

## 3. I tre livelli

| | Gratis | Casa | Tecnico |
|---|---|---|---|
| Per chi | Chiunque | Persona di casa, 1-3 PC della famiglia | Tecnici, negozi, piccole aziende |
| Prezzo proposto | 0 € | **29,90 € una volta** | **59 € all'anno** |
| Durata licenza | - | Senza scadenza (aggiornamenti compresi) | 12 mesi, poi torna Casa/Gratis |
| Colloquio, piano e azioni sicure (Cliente di oggi) | si' | si' | si' |
| Punteggio prima/dopo e report semplice | si' | si' | si' |
| Prestazioni (profilo, app inutili, pulizia profonda) | - | si' | si' |
| Salute dischi | - | si' | si' |
| Ripara Windows (DISM, SFC) | - | si' | si' |
| Passaggio a SSD | - | si' | si' |
| Avvio, Programmi, Pulizia dettagliata, Storico | - | si' | si' |
| Piano completo con azioni avanzate, Registro, Rete avanzata | - | - | si' |
| Misura con i numeri, Consigli tecnici | - | - | si' |
| Report col nome del tecnico e del cliente, storico di piu' PC | - | - | si' |
| Uso su PC di clienti | - | no (licenza personale) | si', senza limite |

I prezzi sono una proposta: li decide Mike e si cambiano senza toccare il codice.

Perche' Casa costa una volta sola: la persona di casa compra volentieri "per sempre" e rifiuta i piccoli
abbonamenti. L'entrata fissa ogni mese arriva dal livello Tecnico, che guadagna usando l'app.

## 4. Come funziona la licenza (riuso dell'esistente)

Oggi: `crates/licenza` verifica offline un file `.lic` con nome, id, emissione, scadenza e `permessi`
(oggi sempre `["tecnico"]`); senza licenza valida l'app e' in modalita' Cliente. `nuova-licenza` emette i file.

Cambi:
- Il campo `permessi` decide il livello: `"tecnico"` → Tecnico, `"casa"` → Casa, nessuna licenza valida → Gratis.
  Il formato del file resta `1`: nessuna licenza gia' emessa smette di funzionare.
- La licenza Casa ha scadenza lontana (es. `2099-12-31`); la Tecnico 12 mesi come oggi.
- Una licenza Tecnico scaduta fa tornare l'app al livello piu' alto ancora valido (Casa se presente, altrimenti
  Gratis): l'app deve quindi considerare tutte le licenze trovate, non solo la prima valida.
- `nuova-licenza emetti` accetta `--livello casa|tecnico` (scorciatoia per `--permessi` e `--mesi`).
- Lo stato dell'app espone `livello: "gratis" | "casa" | "tecnico"` al posto della sola modalita'; l'interfaccia
  mostra le tessere del livello e, per quelle bloccate, la nota "Disponibile con Casa" o "con Tecnico".
- Il motore non cambia: il blocco e' nell'app, come oggi per la modalita' Tecnico.

Copie della licenza: il file non e' legato al PC e, essendo il codice pubblico, chi vuole puo' aggirare il
controllo. E' accettato. Il freno e' sociale e leggero: il nome dell'intestatario compare nell'app ("Licenza di
Mario Rossi") e nei report. Chi paga, paga per comodita', aggiornamenti, versione firmata e supporto.

## 5. Dentro l'app

- Schermata **"Sblocca di piu'"** raggiungibile dalla home Gratis/Casa: tabella dei livelli (sezione 3), due
  bottoni "Compra Casa" e "Compra Tecnico" che aprono il negozio nel browser (nuovi id nell'elenco chiuso di
  `apri_link`, come per Rescuezilla) e il bottone "Ho gia' una licenza" che usa l'importazione esistente.
- Nessun conteggio di prove, nessun promemoria insistente: al massimo una riga discreta nella schermata finale
  del piano Gratis.
- Dove serve la licenza Casa, l'importazione chiede comunque il permesso di amministratore (come oggi), perche'
  la licenza va in `%ProgramData%`.

## 6. Vendita e consegna

Fase 1 (manuale, costo zero):
1. Il cliente compra sul negozio online (Lemon Squeezy o Paddle: da scegliere quando Mike apre la partita IVA).
2. Mike riceve l'email dell'ordine, lancia `nuova-licenza emetti --livello casa --nome "..." --id <n. ordine>`
   e invia il file `.lic` al cliente. Tempo: un paio di minuti per ordine.
3. Il negozio gestisce pagamento, IVA, fattura, rimborsi e la rinuncia al recesso per contenuti digitali.

Fase 2 (solo se gli ordini diventano tanti): consegna automatica con una piccola funzione cloud che riceve la
notifica del negozio e firma la licenza. Richiede di mettere la chiave privata in un servizio esterno: da valutare
a parte, con un documento suo.

## 7. Prerequisiti fuori dal codice (li fa Mike)

1. Parlare con un commercialista; aprire partita IVA in regime forfettario (o la forma che consiglia).
2. Aprire il negozio online e creare i due prodotti.
3. Aggiungere al README una pagina "Acquisto" con prezzi, cosa si riceve, rimborsi, contatto.
4. Aggiornare la sezione Privacy: i dati dell'acquisto (nome, email) li tratta il negozio e Mike per inviare la
   licenza; l'app continua a non inviare nulla.
5. Meglio vendere con l'app firmata (SignPath o Microsoft): la persona di casa si spaventa davanti all'avviso di
   Windows. Si puo' iniziare con i tecnici anche prima della firma.

## 8. Ordine di lavoro proposto

1. **Prova gratuita**: Mike regala qualche licenza Tecnico e Casa a persone che conosce e raccoglie pareri.
2. **Codice** (dopo l'approvazione di questo documento): livelli nella licenza, `--livello` in `nuova-licenza`,
   tessere per livello, schermata "Sblocca di piu'". Una versione 0.5.0.
3. **Vendita**: quando ci sono partita IVA e negozio, si inseriscono i link del negozio e si apre la vendita.

## 9. Approcci considerati

- **Tre livelli con licenza offline (scelto)**: riusa quanto c'e', zero server, zero costi fissi; contro: le
  copie non si possono impedire (accettato, sezione 4).
- **Attivazione online con chiave per PC**: blocca le copie; contro: serve un server sempre acceso, costi,
  dati personali, contrario alla privacy promessa e fragile senza internet. Scartato.
- **Solo donazioni (GitHub Sponsors)**: nessuna burocrazia; contro: incassi molto bassi e imprevedibili.
  Resta possibile in aggiunta.

## 10. Lasciato a chi costruisce

- Nomi esatti dei campi nello stato dell'app e dei passi dell'interfaccia.
- Testo della schermata "Sblocca di piu'", nel tono semplice del resto dell'app.
- Come mostrare le tessere bloccate (grigie con nota, o elenco separato).
