// Mentre il motore applica o ripristina, il menu e lo sblocco della licenza sono spenti: niente navigazione che
// porti a una seconda azione con il PC gia' in modifica.
let inCorso = 0;

export const occupato = () => inCorso > 0;

// Spegne o riaccende i bottoni del menu e della licenza secondo lo stato attuale.
export function aggiornaMenu() {
  for (const b of document.querySelectorAll('#menu button, #licenza button')) b.disabled = occupato();
}

export async function mentreOccupato(promessa) {
  inCorso += 1;
  aggiornaMenu();
  try {
    return await promessa;
  } finally {
    inCorso -= 1;
    aggiornaMenu();
  }
}
