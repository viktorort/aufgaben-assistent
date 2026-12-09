<?php
// Vermittler zwischen Browser und n8n. Haelt den Token, damit er nicht im
// Seitenquelltext steht, und laesst nur die drei bekannten Routen durch.
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

// Bevorzugt eine Ebene ueber der Web-Wurzel. Ist der FTP-Zugang auf das
// Verzeichnis eingesperrt - bei einer eigenen Subdomain der Normalfall -,
// liegt sie daneben und wird per .htaccess gesperrt. Eine PHP-Datei gibt
// ihren Quelltext ohnehin nicht heraus, solange PHP laeuft.
$konfigDatei = null;
foreach ([__DIR__ . '/../aufgaben-konfig.php', __DIR__ . '/aufgaben-konfig.php'] as $kandidat) {
    if (is_file($kandidat)) { $konfigDatei = $kandidat; break; }
}
if ($konfigDatei === null) {
    http_response_code(500);
    echo json_encode(['ok' => false, 'fehler' => 'Zugangsdaten fehlen auf dem Server'], JSON_UNESCAPED_UNICODE);
    exit;
}
$konfig = require $konfigDatei;   // ['basis' => 'https://n8n.example.com/webhook/v1', 'token' => '...']

$routen = [
    'aufgaben' => ['GET',  '/aufgaben'],
    'aufgabe'  => ['POST', '/aufgabe'],
    'aktion'   => ['POST', '/aufgabe/aktion'],
];

$route = $_GET['route'] ?? '';
if (!isset($routen[$route])) {
    http_response_code(400);
    echo json_encode(['ok' => false, 'fehler' => 'Unbekannte Route'], JSON_UNESCAPED_UNICODE);
    exit;
}

[$methode, $pfad] = $routen[$route];
$url = rtrim($konfig['basis'], '/') . $pfad;

// Nur der Bereichsfilter darf weitergegeben werden.
if ($route === 'aufgaben' && isset($_GET['bereich']) && $_GET['bereich'] !== '') {
    $url .= '?bereich=' . rawurlencode((string) $_GET['bereich']);
}

$kopf = [
    'X-Dashboard-Token: ' . $konfig['token'],
    'Accept: application/json',
];

$ch = curl_init($url);
curl_setopt_array($ch, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_TIMEOUT        => 180,
    CURLOPT_CUSTOMREQUEST  => $methode,
]);

if ($methode === 'POST') {
    $rumpf = file_get_contents('php://input');
    if ($rumpf === false || $rumpf === '') {
        $rumpf = '{}';
    }
    // Der Rumpf wird unveraendert durchgereicht; geprueft wird in der Datenbank.
    curl_setopt($ch, CURLOPT_POSTFIELDS, $rumpf);
    $kopf[] = 'Content-Type: application/json; charset=utf-8';
}

curl_setopt($ch, CURLOPT_HTTPHEADER, $kopf);

$antwort = curl_exec($ch);
$status  = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
$fehler  = curl_error($ch);
curl_close($ch);

if ($antwort === false || $status === 0) {
    http_response_code(502);
    echo json_encode([
        'ok' => false,
        'fehler' => 'n8n ist nicht erreichbar' . ($fehler !== '' ? ': ' . $fehler : ''),
    ], JSON_UNESCAPED_UNICODE);
    exit;
}

http_response_code($status);
echo $antwort;
