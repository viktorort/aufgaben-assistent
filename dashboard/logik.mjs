// Reine Darstellungslogik des Dashboards: keine DOM-Zugriffe, keine Anfragen.
// Deshalb mit node --test pruefbar (tests/logik.test.mjs).

// Tage zwischen zwei Datumsangaben der Form JJJJ-MM-TT. Gerechnet wird auf
// den reinen Datumsanteilen in UTC, damit die Zeitumstellung keine Rolle
// spielt: sonst ergaebe eine 23- oder 25-stuendige Nacht einen halben Tag.
function tageZwischen(von, bis) {
  const [vj, vm, vt] = von.split('-').map(Number);
  const [bj, bm, bt] = bis.split('-').map(Number);
  return Math.round((Date.UTC(bj, bm - 1, bt) - Date.UTC(vj, vm - 1, vt)) / 86400000);
}

export function fristText(faellig_am, heute) {
  if (!faellig_am) return '';
  const tage = tageZwischen(heute, faellig_am);
  if (tage === 0) return 'heute';
  if (tage === 1) return 'morgen';
  if (tage < 0) return `seit ${Math.abs(tage)} T`;
  if (tage <= 7) return `in ${tage} T`;
  const [, m, t] = faellig_am.split('-');
  return `${Number(t)}.${Number(m)}.`;
}

export function zeilenText(a, heute) {
  const teile = [];
  if (a.bereich && a.bereich !== 'Unsortiert') teile.push(a.bereich);
  if (heute && a.faellig_am) {
    const f = fristText(a.faellig_am, heute);
    if (f) teile.push(`Frist ${f}`);
  }
  if (a.aufwand) teile.push(a.aufwand);
  if (a.wartet_auf) teile.push(`wartet auf ${a.wartet_auf}`);
  // Weggeschobenes nennt den Tag der Rueckkehr - sonst ist es aus den Augen
  // und aus dem Sinn, und genau das soll es nicht sein.
  if (heute && a.schlummert_bis) {
    const f = fristText(a.schlummert_bis, heute);
    if (f) teile.push(`zurück ${f}`);
  }
  if (typeof a.tage_wartend === 'number') teile.push(`seit ${a.tage_wartend} T`);
  // Erst ab drei Verschiebungen ist der Zaehler ein Signal und kein Rauschen.
  if ((a.verschoben_anzahl || 0) >= 3) teile.push(`${a.verschoben_anzahl}× verschoben`);
  if (a.eingeordnet === false) teile.push('nicht eingeordnet');

  return { titel: a.titel, zusatz: teile.join(' · '), grund: a.rang_grund || '' };
}

// Reihenfolge der Seite. Leere Abschnitte fallen weg, damit die Seite nicht
// von Ueberschriften ohne Inhalt lebt.
const REIHENFOLGE = [
  { schluessel: 'ueberfaellig', titel: 'Überfällig' },
  { schluessel: 'heute',        titel: 'Heute' },
  { schluessel: 'jetzt',        titel: 'Jetzt dran' },
  { schluessel: 'wartet',       titel: 'Wartet auf' },
  { schluessel: 'alles_offen',  titel: 'Alles offen' },
  { schluessel: 'spaeter',      titel: 'Später' },
];

// Die draengendste Aufgabe: ueberfaellig schlaegt heute, heute schlaegt den
// Rang. Sie steht oben als ganzer Satz und wird in der Liste nicht wiederholt.
export function heroAufgabe(gruppen) {
  const g = gruppen || {};
  return (g.ueberfaellig || [])[0] || (g.heute || [])[0] || (g.jetzt || [])[0] || null;
}

// "ausblenden" sind Kennungen, die schon anderswo auf der Seite stehen.
// "Alles offen" zeigt nur, was oben noch nicht vorkam - sonst liest man die
// halbe Liste zweimal. Deshalb heisst der Abschnitt dann auch "Weiteres".
export function abschnitte(gruppen, ausblenden = []) {
  const g = gruppen || {};
  const weg = new Set(ausblenden);
  const obenGezeigt = new Set();

  return REIHENFOLGE
    .map(({ schluessel, titel }) => {
      let aufgaben = (g[schluessel] || []).filter(a => !weg.has(a.id));
      if (schluessel === 'alles_offen') {
        aufgaben = aufgaben.filter(a => !obenGezeigt.has(a.id));
        titel = 'Weiteres';
      } else {
        for (const a of aufgaben) obenGezeigt.add(a.id);
      }
      return { schluessel, titel, aufgaben };
    })
    .filter(a => a.aufgaben.length > 0);
}

// Der Bewertungslauf ist fuer 5:30 geplant. Ist sein Ergebnis aelter als 30
// Stunden, fiel er aus - dann zeigt die Seite einen alten Stand und sagt das.
export function standHinweis(rang_am, jetzt) {
  if (!rang_am) return 'noch nicht bewertet';
  const stunden = (new Date(jetzt) - new Date(rang_am)) / 3600000;
  return stunden > 30 ? 'Stand von gestern' : null;
}
