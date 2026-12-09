// Dashboard: laedt den Stand, zeichnet die Liste, schickt Aktionen.
// Alles ueber api.php - der Token bleibt dort, der Browser sieht ihn nie.

import { fristText, zeilenText, abschnitte, standHinweis, heroAufgabe } from './logik.mjs';

const liste    = document.getElementById('liste');
const drang    = document.getElementById('drang');
const standZ   = document.getElementById('stand');
const meldungZ = document.getElementById('meldung');
const formular = document.getElementById('erfassen');
const feld     = document.getElementById('zuruf');

let bereich = null;
let heute = new Date().toISOString().slice(0, 10);

async function ruf(route, daten) {
  const antwort = await fetch('api.php?route=' + route + (route === 'aufgaben' && bereich
                    ? '&bereich=' + encodeURIComponent(bereich) : ''), {
    method: daten ? 'POST' : 'GET',
    headers: daten ? { 'Content-Type': 'application/json; charset=utf-8' } : undefined,
    body: daten ? JSON.stringify(daten) : undefined,
  });
  const text = await antwort.text();
  let rumpf;
  try { rumpf = JSON.parse(text); } catch { throw new Error('Unlesbare Antwort'); }
  if (!antwort.ok || rumpf.ok === false) {
    throw new Error(rumpf.fehler || 'Fehler ' + antwort.status);
  }
  return rumpf;
}

function melde(text, nochmal) {
  meldungZ.textContent = text;
  meldungZ.hidden = false;
  if (nochmal) {
    const knopf = document.createElement('button');
    knopf.textContent = 'Nochmal versuchen';
    knopf.addEventListener('click', laden);
    meldungZ.append(knopf);
  }
}

function element(tag, klasse, text) {
  const e = document.createElement(tag);
  if (klasse) e.className = klasse;
  if (text !== undefined) e.textContent = text;
  return e;
}

// Der grosse Satz oben: was am meisten draengt - und dort gleich bedienbar.
// Die Aufgabe wird darunter nicht wiederholt.
function zeichneDrang(gruppen) {
  const hero = heroAufgabe(gruppen);
  const ueberfaellig = (gruppen.ueberfaellig || [])[0] === hero && hero;
  drang.textContent = '';
  drang.classList.toggle('ruhig', !ueberfaellig);

  if (!hero) {
    drang.textContent = 'Nichts offen.';
    drang.hidden = false;
    return null;
  }

  const satz = element('p', 'satz');
  if (ueberfaellig) {
    const tage = Math.abs(Math.round(
      (Date.parse(heute) - Date.parse(hero.faellig_am)) / 86400000));
    satz.append(element('span', 'seit', `Seit ${tage} ${tage === 1 ? 'Tag' : 'Tagen'}: `));
  } else {
    satz.append(element('span', 'seit', hero.faellig_am ? 'Heute: ' : 'Als Naechstes: '));
  }
  satz.append(document.createTextNode(hero.titel));
  drang.append(satz);

  const schalter = element('div', 'schalter heroschalter');
  const fertig = element('button', 'erledigt', 'abhaken');
  fertig.addEventListener('click', () => aktion(hero.id, 'erledigt', null));
  const morgen = element('button', null, 'morgen');
  morgen.addEventListener('click', () => aktion(hero.id, 'morgen', null));
  schalter.append(fertig, morgen);
  drang.append(schalter);

  drang.hidden = false;
  return hero.id;
}

function zeichneZeile(a, gruppe) {
  const zeile = element('div', 'zeile' + (gruppe === 'wartet' ? ' wartend' : ''));
  const t = zeilenText(a, heute);

  const haken = element('button', 'haken');
  haken.title = 'Abhaken';
  haken.setAttribute('aria-label', 'Abhaken: ' + a.titel);
  haken.addEventListener('click', () => aktion(a.id, 'erledigt', zeile));
  zeile.append(haken);

  zeile.append(element('p', 'titel', t.titel));
  if (t.zusatz) {
    const z = element('p', 'zusatz');
    // Rueckstand hervorheben, der Rest bleibt ruhig.
    if (a.faellig_am && Date.parse(a.faellig_am) < Date.parse(heute)) {
      z.append(element('span', 'spaet', fristText(a.faellig_am, heute)));
      z.append(document.createTextNode(' · ' + t.zusatz.replace(/^Frist [^·]+· ?/, '')));
    } else {
      z.textContent = t.zusatz;
    }
    zeile.append(z);
  }
  if (t.grund) zeile.append(element('p', 'grund', t.grund));

  const schalter = element('div', 'schalter');
  if (gruppe === 'spaeter') {
    // Was weggeschoben wurde, muss man auch zurueckholen koennen.
    const zurueck = element('button', null, 'zurückholen');
    zurueck.addEventListener('click', () =>
      aendern(a.id, { schlummert_bis: '' }, zeile));
    schalter.append(zurueck);
  } else if (gruppe !== 'wartet') {
    // Eine wartende Aufgabe zu verschieben bewirkt nichts - der Knopf fehlt dort.
    const morgen = element('button', null, 'morgen');
    morgen.addEventListener('click', () => aktion(a.id, 'morgen', zeile));
    schalter.append(morgen);
  }
  const umbenennen = element('button', null, 'bearbeiten');
  umbenennen.addEventListener('click', () => bearbeiten(a));
  schalter.append(umbenennen);
  zeile.append(schalter);

  return zeile;
}

function zeichne(stand) {
  liste.textContent = '';
  meldungZ.hidden = true;
  heute = (stand.stand || '').slice(0, 10) || heute;

  const heroId = zeichneDrang(stand.gruppen || {});

  const hinweis = standHinweis(stand.rang_am, stand.stand);
  standZ.textContent = hinweis ? hinweis : '';
  standZ.hidden = !hinweis;

  const teile = abschnitte(stand.gruppen, heroId ? [heroId] : []);
  if (teile.length === 0 && !heroId) {
    liste.append(element('p', 'leer',
      'Nichts offen. Wenn dir etwas einfaellt, schreib es oben hin.'));
    return;
  }

  for (const teil of teile) {
    const abschnitt = document.createElement('section');
    const h = element('h2', null, teil.titel);
    h.append(element('span', 'zahl', String(teil.aufgaben.length)));
    abschnitt.append(h);
    for (const a of teil.aufgaben) abschnitt.append(zeichneZeile(a, teil.schluessel));
    liste.append(abschnitt);
  }

  if ((stand.bereiche || []).length > 1) {
    const leiste = element('div', 'bereiche');
    for (const b of ['alle', ...stand.bereiche]) {
      const knopf = element('button', null, b);
      const aktiv = (b === 'alle' && !bereich) || b === bereich;
      knopf.setAttribute('aria-pressed', String(aktiv));
      knopf.addEventListener('click', () => {
        bereich = (b === 'alle') ? null : b;
        laden();
      });
      leiste.append(knopf);
    }
    liste.append(leiste);
  }
}

async function laden() {
  try {
    zeichne(await ruf('aufgaben'));
  } catch (e) {
    meldungZ.textContent = '';
    melde('Die Liste ist gerade nicht erreichbar: ' + e.message, true);
  }
}

async function aktion(id, was, zeile) {
  try {
    await ruf('aktion', { id, aktion: was });
    if (zeile) {
      zeile.classList.add('weg');
      setTimeout(laden, 300);
    } else {
      laden();
    }
  } catch (e) {
    melde('Das hat nicht geklappt: ' + e.message, false);
  }
}

async function aendern(id, felder, zeile) {
  try {
    await ruf('aktion', { id, aktion: 'aendern', felder });
    if (zeile) {
      zeile.classList.add('weg');
      setTimeout(laden, 300);
    } else {
      laden();
    }
  } catch (e) {
    melde('Das hat nicht geklappt: ' + e.message, false);
  }
}

async function bearbeiten(a) {
  const neu = window.prompt('Aufgabe', a.titel);
  if (neu === null || neu.trim() === '' || neu === a.titel) return;
  try {
    await ruf('aktion', { id: a.id, aktion: 'aendern', felder: { titel: neu.trim() } });
    laden();
  } catch (e) {
    melde('Das hat nicht geklappt: ' + e.message, false);
  }
}

formular.addEventListener('submit', async (e) => {
  e.preventDefault();
  const text = feld.value.trim();
  if (!text) return;
  feld.disabled = true;
  try {
    // Wie bei Telegram: der Rohtext geht durch die Einordnung.
    await ruf('aufgabe', { original: text, quelle: 'dashboard' });
    feld.value = '';
    laden();
  } catch (err) {
    melde('Nicht erfasst: ' + err.message, false);
  } finally {
    feld.disabled = false;
    feld.focus();
  }
});

laden();
