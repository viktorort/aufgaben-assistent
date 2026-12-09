// Vorschau-Server fuer die Dashboard-Dateien.
// Ersetzt api.php durch dieselbe Weiterleitung in JavaScript, damit die Seite
// ohne PHP mit echten Daten geprueft werden kann.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, extname } from 'node:path';
import { fileURLToPath } from 'node:url';

// fileURLToPath, weil der Projektpfad Leerzeichen enthaelt.
const VERZEICHNIS = fileURLToPath(new URL('../dashboard/', import.meta.url));
const BASIS = process.env.AUFGABEN_BASIS || 'https://n8n.example.com/webhook/v1';
const TOKEN = (await readFile(join(homedir(), '.config/aufgaben-dashboard/token'), 'utf8')).trim();

const TYPEN = {
  '.html': 'text/html; charset=utf-8',
  '.css':  'text/css; charset=utf-8',
  '.js':   'text/javascript; charset=utf-8',
  '.mjs':  'text/javascript; charset=utf-8',
};

const ROUTEN = {
  aufgaben: ['GET',  '/aufgaben'],
  aufgabe:  ['POST', '/aufgabe'],
  aktion:   ['POST', '/aufgabe/aktion'],
};

const server = createServer(async (anfrage, antwort) => {
  const url = new URL(anfrage.url, 'http://localhost');

  if (url.pathname === '/api.php') {
    const route = url.searchParams.get('route');
    if (!ROUTEN[route]) {
      antwort.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' });
      return antwort.end(JSON.stringify({ ok: false, fehler: 'Unbekannte Route' }));
    }
    const [methode, pfad] = ROUTEN[route];
    let ziel = BASIS + pfad;
    const bereich = url.searchParams.get('bereich');
    if (route === 'aufgaben' && bereich) ziel += '?bereich=' + encodeURIComponent(bereich);

    let rumpf;
    if (methode === 'POST') {
      rumpf = await new Promise((fertig) => {
        let d = '';
        anfrage.on('data', (s) => (d += s));
        anfrage.on('end', () => fertig(d || '{}'));
      });
    }
    const weiter = await fetch(ziel, {
      method: methode,
      headers: {
        'X-Dashboard-Token': TOKEN,
        ...(methode === 'POST' ? { 'Content-Type': 'application/json; charset=utf-8' } : {}),
      },
      body: rumpf,
    });
    const text = await weiter.text();
    antwort.writeHead(weiter.status, { 'Content-Type': 'application/json; charset=utf-8' });
    return antwort.end(text);
  }

  const datei = url.pathname === '/' ? 'index.html' : url.pathname.slice(1);
  try {
    const inhalt = await readFile(VERZEICHNIS + datei);
    antwort.writeHead(200, { 'Content-Type': TYPEN[extname(datei)] || 'application/octet-stream' });
    antwort.end(inhalt);
  } catch {
    antwort.writeHead(404).end('nicht gefunden');
  }
});

server.listen(8731, () => console.log('Vorschau auf http://localhost:8731'));
