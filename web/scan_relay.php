<?php
// Upload next to your web POS (HTTPS only). Phone sends ?pin=&code=, the page polls ?pin=&poll=1.
header('Cache-Control: no-store');
$pin = $_GET['pin'] ?? '';
if (!is_string($pin) || !preg_match('/^\d{12}$/', $pin)) { http_response_code(403); exit; }
$file = sys_get_temp_dir() . '/scan_' . hash('sha256', __DIR__ . $pin);
$poll = isset($_GET['poll']);
// The phone may only send to a code that an open POS page has created.
if (!$poll && (!is_file($file) || time() - filemtime($file) > 60)) { http_response_code(403); exit; }
$h = fopen($file, 'c+');
flock($h, LOCK_EX);
$list = json_decode(stream_get_contents($h), true) ?: [];
if ($poll) {
    header('Content-Type: application/json');
    echo json_encode($list);
    $list = [];
} else {
    $code = substr((string)($_GET['code'] ?? ''), 0, 200);
    if ($code !== '' && count($list) < 50) $list[] = $code;
    echo $code === '' ? 'Connected. Scan a medicine.' : 'Sent: ' . $code;
}
ftruncate($h, 0); rewind($h); fwrite($h, json_encode($list)); touch($file);
flock($h, LOCK_UN);
