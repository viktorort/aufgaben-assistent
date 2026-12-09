import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fristText, zeilenText, abschnitte, standHinweis, heroAufgabe } from '../dashboard/logik.mjs';

test('fristText nennt heute, morgen und den Rueckstand', () => {
  assert.equal(fristText('2026-11-03', '2026-11-03'), 'heute');
  assert.equal(fristText('2026-11-04', '2026-11-03'), 'morgen');
  assert.equal(fristText('2026-10-28', '2026-11-03'), 'seit 6 T');
  assert.equal(fristText(null, '2026-11-03'), '');
});

test('fristText nennt ferne Fristen mit Datum', () => {
  assert.equal(fristText('2026-11-30', '2026-11-03'), '30.11.');
});

test('fristText haelt die Zeitumstellung aus', () => {
  // In der Nacht zum 25.10.2026 wird die Uhr zurueckgestellt.
  assert.equal(fristText('2026-10-26', '2026-10-25'), 'morgen');
  assert.equal(fristText('2026-10-25', '2026-10-24'), 'morgen');
  assert.equal(fristText('2026-10-24', '2026-10-25'), 'seit 1 T');
});

test('zeilenText zeigt den Verschiebe-Zaehler erst ab drei', () => {
  const zwei = zeilenText({ titel: 'A', bereich: 'Privat', verschoben_anzahl: 2, aufwand: 'kurz' });
  assert.ok(!zwei.zusatz.includes('verschoben'));
  const drei = zeilenText({ titel: 'A', bereich: 'Privat', verschoben_anzahl: 3, aufwand: 'kurz' });
  assert.ok(drei.zusatz.includes('3× verschoben'));
});

test('zeilenText markiert nicht eingeordnete Aufgaben', () => {
  const z = zeilenText({ titel: 'A', eingeordnet: false, verschoben_anzahl: 0 });
  assert.ok(z.zusatz.includes('nicht eingeordnet'));
});

test('zeilenText laesst Unsortiert als Bereich weg', () => {
  const z = zeilenText({ titel: 'A', bereich: 'Unsortiert', verschoben_anzahl: 0, aufwand: 'kurz' });
  assert.ok(!z.zusatz.includes('Unsortiert'));
});

test('zeilenText gibt die Begruendung getrennt zurueck', () => {
  const z = zeilenText({ titel: 'A', rang_grund: 'in vier Minuten vom Tisch', verschoben_anzahl: 0 });
  assert.equal(z.grund, 'in vier Minuten vom Tisch');
  assert.equal(z.titel, 'A');
});

test('abschnitte laesst leere Gruppen aus und haelt die Reihenfolge', () => {
  const gruppen = {
    ueberfaellig: [{ id: 1, titel: 'U' }],
    heute: [],
    jetzt: [{ id: 2, titel: 'J' }],
    wartet: [{ id: 3, titel: 'W' }],
    alles_offen: [{ id: 1, titel: 'U' }, { id: 2, titel: 'J' }],
  };
  const a = abschnitte(gruppen);
  // "Alles offen" faellt weg: beide Eintraege stehen schon weiter oben.
  assert.deepEqual(a.map(x => x.titel), ['Überfällig', 'Jetzt dran', 'Wartet auf']);
  assert.equal(a[0].aufgaben.length, 1);
});

test('abschnitte gibt bei voelliger Leere eine leere Liste', () => {
  assert.deepEqual(abschnitte({ ueberfaellig: [], heute: [], jetzt: [], wartet: [], alles_offen: [] }), []);
});

test('abschnitte vertraegt fehlende Gruppen', () => {
  assert.deepEqual(abschnitte({}), []);
});

test('standHinweis meldet alten Stand erst nach 30 Stunden', () => {
  const jetzt = '2026-11-03T08:00:00+01:00';
  assert.equal(standHinweis('2026-11-02T04:00:00+01:00', jetzt), null);      // 28 Stunden
  assert.equal(standHinweis('2026-11-02T01:00:00+01:00', jetzt), 'Stand von gestern'); // 31 Stunden
  assert.equal(standHinweis(null, jetzt), 'noch nicht bewertet');
});

test('heroAufgabe nimmt die aelteste ueberfaellige', () => {
  const g = { ueberfaellig: [{ id: 1, titel: 'U' }], heute: [{ id: 2, titel: 'H' }], jetzt: [{ id: 3 }] };
  assert.equal(heroAufgabe(g).id, 1);
});

test('heroAufgabe faellt auf heute und dann auf jetzt zurueck', () => {
  assert.equal(heroAufgabe({ ueberfaellig: [], heute: [{ id: 2 }], jetzt: [{ id: 3 }] }).id, 2);
  assert.equal(heroAufgabe({ ueberfaellig: [], heute: [], jetzt: [{ id: 3 }] }).id, 3);
  assert.equal(heroAufgabe({ ueberfaellig: [], heute: [], jetzt: [] }), null);
  assert.equal(heroAufgabe({}), null);
});

test('abschnitte blendet genannte Kennungen aus', () => {
  const g = {
    ueberfaellig: [{ id: 1, titel: 'U' }],
    heute: [{ id: 2, titel: 'H' }],
    jetzt: [], wartet: [], alles_offen: [{ id: 1 }, { id: 2 }],
  };
  const a = abschnitte(g, [1]);
  assert.deepEqual(a.map(x => x.titel), ['Heute']);
});

test('alles_offen zeigt nur, was oben noch nicht stand', () => {
  const g = {
    ueberfaellig: [{ id: 1, titel: 'U' }],
    heute: [], jetzt: [{ id: 2, titel: 'J' }], wartet: [{ id: 3, titel: 'W' }],
    alles_offen: [{ id: 1, titel: 'U' }, { id: 2, titel: 'J' }, { id: 4, titel: 'X' }],
  };
  const a = abschnitte(g, []);
  const rest = a.find(x => x.schluessel === 'alles_offen');
  assert.equal(rest.titel, 'Weiteres');
  assert.deepEqual(rest.aufgaben.map(x => x.id), [4]);
});

test('Weiteres faellt weg, wenn alles schon oben steht', () => {
  const g = {
    ueberfaellig: [{ id: 1 }], heute: [], jetzt: [], wartet: [],
    alles_offen: [{ id: 1 }],
  };
  assert.equal(abschnitte(g, []).some(x => x.schluessel === 'alles_offen'), false);
});

test('zeilenText nennt bei weggeschobenen Aufgaben den Tag der Rueckkehr', () => {
  const z = zeilenText({ titel: 'A', schlummert_bis: '2026-11-04', verschoben_anzahl: 0 }, '2026-11-03');
  assert.ok(z.zusatz.includes('zurück morgen'), z.zusatz);
  const w = zeilenText({ titel: 'A', schlummert_bis: '2026-11-30', verschoben_anzahl: 0 }, '2026-11-03');
  assert.ok(w.zusatz.includes('zurück 30.11.'), w.zusatz);
});

test('abschnitte stellt Spaeter ans Ende', () => {
  const g = {
    ueberfaellig: [], heute: [], jetzt: [{ id: 1, titel: 'J' }], wartet: [],
    alles_offen: [{ id: 1, titel: 'J' }], spaeter: [{ id: 9, titel: 'S' }],
  };
  assert.deepEqual(abschnitte(g).map(x => x.titel), ['Jetzt dran', 'Später']);
});

test('Spaeter wird nicht als Doppelung ausgeblendet', () => {
  const g = { ueberfaellig: [], heute: [], jetzt: [], wartet: [],
              alles_offen: [], spaeter: [{ id: 9, titel: 'S' }] };
  assert.equal(abschnitte(g).length, 1);
});
