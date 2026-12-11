// Rete di sicurezza dell'avvio: script classico (non modulo), caricato prima di main.js.
// Se il grafo di moduli non parte (import rifiutato dal WebView, errore di sintassi, file
// mancante nel pacchetto) main.js non segnala l'avvio e qui si mostra un messaggio con i
// passi di recupero, invece di lasciare la finestra vuota. main.js imposta
// window.__vmccAvviato = true dopo la prima schermata disegnata.
(function () {
  var primoErrore = '';
  window.addEventListener('error', function (evento) {
    if (!primoErrore && evento && evento.message) primoErrore = String(evento.message);
  });
  function mostraRecupero() {
    if (window.__vmccAvviato) return;
    var schermo = document.getElementById('schermo');
    if (!schermo || schermo.childNodes.length > 0) return;
    var italiano = String(navigator.language || '').slice(0, 2).toLowerCase() === 'it';
    var titolo = italiano ? 'VM ClearCheck non si è avviato' : 'VM ClearCheck did not start';
    var testo = italiano
      ? 'La schermata principale non si è caricata. Chiudi e riapri l\'app; se il problema resta, reinstalla VM ClearCheck dall\'ultima versione. Nessuna modifica è stata fatta al PC.'
      : 'The main screen did not load. Close and reopen the app; if the problem persists, reinstall VM ClearCheck from the latest version. No changes were made to this PC.';
    var dettaglio = primoErrore
      ? (italiano ? 'Dettaglio tecnico: ' : 'Technical detail: ') + primoErrore
      : '';
    schermo.replaceChildren();
    var sezione = document.createElement('section');
    sezione.className = 'scheda';
    var h = document.createElement('h2');
    h.textContent = titolo;
    var p = document.createElement('p');
    p.textContent = testo;
    sezione.appendChild(h);
    sezione.appendChild(p);
    if (dettaglio) {
      var d = document.createElement('p');
      d.textContent = dettaglio;
      sezione.appendChild(d);
    }
    schermo.appendChild(sezione);
  }
  // main.js segnala subito un avvio fallito; il timeout copre il caso in cui il grafo di
  // moduli non parte affatto e main.js non viene mai eseguito.
  window.addEventListener('vmcc-avvio-fallito', mostraRecupero);
  window.setTimeout(mostraRecupero, 6000);
})();
