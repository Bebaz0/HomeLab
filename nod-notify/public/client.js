// Carregado pelo Nod (patch 0002). Regista o service worker, subscreve push na PWA
// e avisa o nod-notify enquanto o Nod está visível, para não notificar nessa altura.
(() => {
  const base = '/nod-push';
  const post = (path, body) =>
    fetch(base + path, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', 'X-Nod-Push': '1' },
      body: JSON.stringify(body ?? {}),
      keepalive: true,
    }).catch(() => {});

  // Diagnóstico do scroll (ligado com DEBUG_CLIENT=1 no nod-notify).
  let debugging = false;
  try {
    if (localStorage.getItem('nod-push-debug') === '1') startDebug();
  } catch {}
  fetch(base + '/key', { credentials: 'same-origin' })
    .then((response) => (response.ok ? response.json() : {}))
    .then(({ debug }) => {
      try {
        if (debug) localStorage.setItem('nod-push-debug', '1');
        else localStorage.removeItem('nod-push-debug');
      } catch {}
      if (debug) startDebug();
    })
    .catch(() => {});
  function startDebug() {
    if (debugging) return;
    debugging = true;
    const lines = [];
    const t0 = Date.now();
    const list = () => document.querySelector('.conversation-scroll');
    const info = (el) => {
      const e = el || list();
      return e ? `top=${Math.round(e.scrollTop)} h=${e.scrollHeight} ch=${e.clientHeight}` : 'sem-lista';
    };
    const add = (what) => {
      lines.push(`${Date.now() - t0}ms ${what} | ${info()} focus=${document.hasFocus()} vis=${document.visibilityState} vv=${Math.round(window.visualViewport?.height ?? 0)}/${Math.round(window.visualViewport?.offsetTop ?? 0)} win=${Math.round(window.scrollY)} div=${!!document.querySelector('.unread-divider')}`);
      if (lines.length > 400) lines.shift();
    };
    const where = () => (new Error().stack || '').split('\n').slice(2, 6).map((l) => l.trim().replace(/https?:[^)]*\//, '')).join(' < ');
    const desc = Object.getOwnPropertyDescriptor(Element.prototype, 'scrollTop');
    Object.defineProperty(Element.prototype, 'scrollTop', {
      configurable: true,
      get() { return desc.get.call(this); },
      set(value) {
        if (this.classList?.contains('conversation-scroll')) add(`set scrollTop=${Math.round(value)} @ ${where()}`);
        desc.set.call(this, value);
      },
    });
    const sto = Element.prototype.scrollTo;
    Element.prototype.scrollTo = function (...args) {
      if (this.classList?.contains('conversation-scroll')) add(`scrollTo ${JSON.stringify(args[0])} @ ${where()}`);
      return sto.apply(this, args);
    };
    const siv = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function (...args) {
      add(`scrollIntoView ${this.className || this.tagName} ${JSON.stringify(args[0])} @ ${where()}`);
      return siv.apply(this, args);
    };
    let last = null;
    document.addEventListener('scroll', (event) => {
      if (!event.target.classList?.contains('conversation-scroll')) return;
      const top = Math.round(event.target.scrollTop);
      if (last !== null && Math.abs(top - last) > 150) add(`SALTO ${last} -> ${top}`);
      last = top;
    }, true);
    for (const name of ['focusin', 'focusout', 'touchstart', 'submit']) document.addEventListener(name, (e) => add(`${name} ${e.target?.className || e.target?.tagName || ''}`.slice(0, 120)), true);
    window.visualViewport?.addEventListener('resize', () => add('vv-resize'));
    document.addEventListener('visibilitychange', () => add('visibility'));
    window.addEventListener('focus', () => add('window-focus'));
    window.addEventListener('blur', () => add('window-blur'));
    add('debug-start ' + navigator.userAgent.slice(0, 80));
    setInterval(() => {
      if (!lines.length) return;
      post('/debug', { lines: lines.splice(0) });
    }, 3000);
  }

  // Presença: em qualquer cliente (telemóvel ou Mac).
  const visible = () => document.visibilityState === 'visible';
  const ping = () => visible() && post('/presence', { visible: true });
  document.addEventListener('visibilitychange', () =>
    post('/presence', { visible: visible() }),
  );
  ping();
  setInterval(ping, 20000);

  // Push: só na app instalada no ecrã principal.
  const standalone =
    window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  if (!standalone || !('serviceWorker' in navigator) || !('PushManager' in window)) return;

  const toKey = (b64) => {
    const raw = atob((b64 + '='.repeat((4 - (b64.length % 4)) % 4)).replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(raw, (c) => c.charCodeAt(0));
  };

  (async () => {
    const registration = await navigator.serviceWorker.register(base + '/sw.js', { scope: '/' });
    const keyResponse = await fetch(base + '/key', { credentials: 'same-origin' });
    if (!keyResponse.ok) return;
    const { publicKey } = await keyResponse.json();
    const existing = await registration.pushManager.getSubscription();
    if (existing) return post('/subscribe', existing.toJSON());
    if (Notification.permission === 'denied') return;
    // O iOS exige um gesto do utilizador: subscreve no primeiro toque.
    const subscribe = async () => {
      document.removeEventListener('pointerup', subscribe, true);
      try {
        if (Notification.permission !== 'granted' && (await Notification.requestPermission()) !== 'granted') return;
        const subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: toKey(publicKey),
        });
        await post('/subscribe', subscription.toJSON());
      } catch (error) {
        console.warn('nod-push: subscrição falhou', error);
      }
    };
    document.addEventListener('pointerup', subscribe, true);
  })().catch((error) => console.warn('nod-push:', error));
})();
