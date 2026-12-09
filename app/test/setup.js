// I test dell'interfaccia girano in italiano: la lingua salvata vince sul rilevamento
// (in jsdom navigator.language e' en-US, e con l'inglese disponibile i testi cambierebbero).
try {
  localStorage.setItem('vm-clearcheck-lingua', 'it');
} catch { /* senza localStorage lingua.js ripiega comunque sull'italiano */ }
