// Add to the POS page: <script src="scan_link.js" data-input="#YOUR_SEARCH_BOX_ID"></script>
(() => {
  const selector = document.currentScript.dataset.input;
  let pin = localStorage.getItem('scanPin');
  if (!pin) {
    pin = Array.from(crypto.getRandomValues(new Uint8Array(12)), n => n % 10).join('');
    localStorage.setItem('scanPin', pin);
  }
  const url = new URL('scan_relay.php', location.href).href;
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'Link phone scanner';
  button.style.cssText = 'position:fixed;right:12px;bottom:12px;z-index:9999;padding:10px';
  button.onclick = () => prompt(`In the phone app, enter this link and code ${pin}`, url);
  document.body.append(button);
  async function poll() {
    try {
      const codes = await (await fetch(`${url}?pin=${pin}&poll=1`)).json();
      const box = document.querySelector(selector);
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
