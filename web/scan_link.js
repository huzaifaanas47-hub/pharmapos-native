// Add to every page that needs scans: <script src="/PATH/scan_link.js" data-input="#YOUR_SEARCH_BOX_ID"></script>
// Scans go to the focused text box, otherwise to data-input.
(() => {
  const selector = document.currentScript.dataset.input;
  let pin = localStorage.getItem('scanPin');
  if (!pin) {
    pin = Array.from(crypto.getRandomValues(new Uint8Array(12)), n => n % 10).join('');
    localStorage.setItem('scanPin', pin);
  }
  const url = new URL('scan_relay.php', document.currentScript.src).href;
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'Link phone scanner';
  button.style.cssText = 'position:fixed;right:12px;bottom:12px;z-index:9999;padding:10px';
  const panel = document.createElement('div');
  panel.style.cssText = 'display:none;position:fixed;right:12px;bottom:64px;z-index:9999;padding:16px;background:#fff';
  button.onclick = () => { panel.style.display = panel.style.display === 'none' ? 'block' : 'none'; };
  const lib = document.createElement('script');
  lib.src = 'https://cdnjs.cloudflare.com/ajax/libs/qrcodejs/1.0.0/qrcode.min.js';
  lib.onload = () => new QRCode(panel, { text: `pharmapos://link?pin=${pin}&url=${encodeURIComponent(url)}`, width: 220, height: 220 });
  document.head.append(lib);
  document.body.append(panel);
  document.body.append(button);
  async function poll() {
    if (document.visibilityState !== 'visible') return setTimeout(poll, 1000);
    try {
      const codes = await (await fetch(`${url}?pin=${pin}&poll=1`)).json();
      const active = document.activeElement;
      const box = active && active.matches('input:not([type=password]), textarea') ? active : document.querySelector(selector);
      for (const code of box ? codes : []) {
        box.value = code;
        box.dispatchEvent(new Event('input', { bubbles: true }));
        box.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', keyCode: 13, bubbles: true }));
      }
    } catch (e) { console.warn('Scanner link:', e); }
    setTimeout(poll, 1000);
  }
  poll();
})();
