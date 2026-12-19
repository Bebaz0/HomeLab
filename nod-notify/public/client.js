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
