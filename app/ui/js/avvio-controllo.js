// Controllo di avvio: script classico (non un modulo), caricato prima di js/main.js.
// Se il grafo dei moduli non parte (per esempio un WebView2 troppo vecchio per la
// sintassi usata), main.js non esegue nulla e la schermata resterebbe vuota senza
// spiegazioni. Questo controllo aspetta qualche secondo e, se l'app non si e'
// avviata, scrive nella schermata cosa e' successo e cosa fare. Non dipende da
// nessun modulo: deve funzionare anche quando tutto il resto e' fermo.
(function () {
  var errore = null;
  window.addEventListener('error', function (e) {
    if (!errore && e && e.message) errore = String(e.message);
  });
  window.__ccAvvioControllo = setTimeout(function () {
    if (window.__ccAvviata) return;
    var schermo = document.getElementById('schermo');
    if (!schermo) return;
    schermo.textContent = '';
    var titolo = document.createElement('h2');
    titolo.textContent = 'VM ClearCheck non si e\u2019 avviato';
    var testo = document.createElement('p');
    testo.textContent =
      'L\u2019interfaccia non ha finito di caricarsi. Di solito succede quando il componente ' +
      'WebView2 di Windows non e\u2019 aggiornato. Aggiorna Microsoft Edge/WebView2, poi riapri ' +
      'VM ClearCheck. Se resta cosi\u2019, fai una foto di questa schermata e mandala a chi ti ' +
      'ha dato il programma: nessuna modifica e\u2019 stata fatta al PC.';
    schermo.appendChild(titolo);
    schermo.appendChild(testo);
    if (errore) {
      var dettaglio = document.createElement('p');
      dettaglio.textContent = 'Dettaglio tecnico: ' + errore;
      schermo.appendChild(dettaglio);
    }
  }, 10000);
})();
