// nod-notify: notifica cada resposta nova do Nod e dos agentes por Web Push (PWA)
// ou, sem subscrições, pelo ntfy. Só notifica quando o Nod não está visível.
import http from 'node:http';
import https from 'node:https';
import { readFile, writeFile, rename, mkdir } from 'node:fs/promises';
import { timingSafeEqual } from 'node:crypto';
import { join } from 'node:path';
import * as webpush from 'web-push';
const env = (name, fallback) => {
  const value = process.env[name] ?? fallback;
  if (value === undefined || value === '') throw new Error(`Falta ${name}`);
  return value;
};
const NOD_URL = env('NOD_URL').replace(/\/$/, ''); // ex.: http://nod-server:3000
const NOD_HOST = process.env.NOD_HOST || ''; // Host que o Nod aceita (NOD_PUBLIC_URL)
const NOD_TOKEN = env('NOD_AUTH_TOKEN');
const NTFY_URL = process.env.NTFY_URL || ''; // ex.: https://pi.example.ts.net/nod (alternativa)
const NTFY_TOKEN = process.env.NTFY_TOKEN || '';
const CLICK_URL = process.env.CLICK_URL || '';
const PREVIEW_CHARS = Number(process.env.PREVIEW_CHARS || 240);
const POLL_MS = Number(process.env.POLL_MS || 60_000);
const DEBOUNCE_MS = Number(process.env.DEBOUNCE_MS || 2_500);
const DRY_RUN = process.env.DRY_RUN === '1';
const PORT = Number(process.env.PORT || 8080);
const DATA = process.env.DATA_DIR || '/data';
const VAPID_SUBJECT = process.env.VAPID_SUBJECT || 'mailto:nod-notify@example.com';
const PRESENCE_MS = Number(process.env.PRESENCE_MS || 45_000);

const log = (...args) => console.log(new Date().toISOString(), ...args);
const headers = {
  Authorization: `Bearer ${NOD_TOKEN}`,
  ...(NOD_HOST ? { Host: NOD_HOST } : {}),
};

// node:http em vez de fetch: o fetch ignora o cabeçalho Host, e o Nod só aceita o seu Host.
function nod(path, extra = {}) {
  const url = new URL(NOD_URL + path);
  const client = url.protocol === 'https:' ? https : http;
  return new Promise((resolve, reject) => {
    const request = client.request(url, { headers: { ...headers, ...extra } }, (response) => {
      if (response.statusCode !== 200) {
        response.resume();
        return reject(new Error(`${path}: HTTP ${response.statusCode}`));
      }
      resolve(response);
    });
    request.setTimeout(30_000, () => request.destroy(new Error(`${path}: timeout`)));
    request.on('error', reject);
    request.end();
  });
}
async function nodJson(path) {
  const response = await nod(path);
  let body = '';
  for await (const chunk of response) body += chunk;
  return JSON.parse(body);
}

function preview(text) {
  const clean = String(text ?? '')
    .replace(/```[\s\S]*?```/g, '[código]')
    .replace(/[*_`#>]+/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  return clean.length > PREVIEW_CHARS ? clean.slice(0, PREVIEW_CHARS - 1) + '…' : clean;
}

async function pushNtfy({ title, body, priority = 3, tags = [] }) {
  // Publicação em JSON (aceita UTF-8 no título); NTFY_URL = https://<servidor>/<tópico>
  const url = new URL(NTFY_URL);
  const topic = url.pathname.replace(/^\/+|\/+$/g, '');
  const response = await fetch(url.origin + '/', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(NTFY_TOKEN ? { Authorization: `Bearer ${NTFY_TOKEN}` } : {}),
    },
    body: JSON.stringify({
      topic,
      title,
      message: body,
      priority,
      ...(tags.length ? { tags } : {}),
      ...(CLICK_URL ? { click: CLICK_URL } : {}),
    }),
  });
  if (!response.ok) log('ntfy falhou', response.status, await response.text().catch(() => ''));
  else log('enviado', title);
}

// ---- Web Push ----
let vapid;
let subscriptions = [];
let lastVisibleAt = 0;
const subsFile = join(DATA, 'subscriptions.json');
async function saveSubscriptions() {
  await writeFile(subsFile + '.tmp', JSON.stringify(subscriptions, null, 2), { mode: 0o600 });
  await rename(subsFile + '.tmp', subsFile);
}
async function loadKeys() {
  await mkdir(DATA, { recursive: true });
  const keysFile = join(DATA, 'vapid.json');
  try {
    vapid = JSON.parse(await readFile(keysFile, 'utf8'));
  } catch {
    vapid = webpush.generateVAPIDKeys();
    await writeFile(keysFile, JSON.stringify(vapid), { mode: 0o600 });
    log('chaves VAPID novas geradas');
  }
  webpush.setVapidDetails(VAPID_SUBJECT, vapid.publicKey, vapid.privateKey);
  try {
    subscriptions = JSON.parse(await readFile(subsFile, 'utf8'));
  } catch {
    subscriptions = [];
  }
  log(`${subscriptions.length} subscrições push`);
}
async function pushWeb(item) {
  const payload = JSON.stringify({
    title: item.title,
    body: item.body,
    tag: item.tag,
    url: '/' + (item.path || ''),
  });
  let changed = false;
  for (const subscription of [...subscriptions]) {
    try {
      await webpush.sendNotification(subscription, payload, { TTL: 3600, urgency: item.priority >= 4 ? 'high' : 'normal' });
    } catch (error) {
      if (error.statusCode === 404 || error.statusCode === 410) {
        subscriptions = subscriptions.filter((entry) => entry.endpoint !== subscription.endpoint);
        changed = true;
        log('subscrição expirada removida');
      } else log('web push falhou', error.statusCode ?? '', error.body ?? error.message);
    }
  }
  if (changed) await saveSubscriptions();
  log('push enviado', item.title);
}
async function push(item) {
  if (!item.body) return;
  if (Date.now() - lastVisibleAt < PRESENCE_MS) return log('Nod visível, sem notificação:', item.title);
  if (DRY_RUN) return log('DRY', item.title, '|', item.body);
  if (subscriptions.length) return pushWeb(item);
  if (NTFY_URL) return pushNtfy(item);
  log('sem subscrições nem ntfy:', item.title);
}

// ---- Servidor para a PWA (/nod-push/*, via Caddy na origem do Nod) ----
function authorized(request) {
  const expected = Buffer.from(NOD_TOKEN);
  return (request.headers.cookie ?? '').split(';').some((part) => {
    const [name, ...rest] = part.trim().split('=');
    if (!name.startsWith('nod-access-')) return false;
    const value = Buffer.from(rest.join('='));
    return value.length === expected.length && timingSafeEqual(value, expected);
  });
}
const files = {
  '/nod-push/sw.js': 'sw.js',
  '/nod-push/client.js': 'client.js',
};
http
  .createServer(async (request, response) => {
    const path = (request.url ?? '').split('?')[0];
    const send = (status, body, headers = {}) => {
      response.writeHead(status, { 'Cache-Control': 'no-store', ...headers });
      response.end(body);
    };
    try {
      if (request.method === 'GET' && files[path]) {
        const body = await readFile(new URL('./public/' + files[path], import.meta.url));
        return send(200, body, {
          'Content-Type': 'text/javascript; charset=utf-8',
          'Service-Worker-Allowed': '/',
        });
      }
      if (request.method === 'GET' && path === '/healthz') return send(200, 'ok');
      if (!authorized(request)) return send(401, 'unauthorized');
      if (request.method === 'GET' && path === '/nod-push/key')
        return send(200, JSON.stringify({ publicKey: vapid.publicKey, debug: process.env.DEBUG_CLIENT === '1' }), {
          'Content-Type': 'application/json',
        });
      if (request.method !== 'POST' || request.headers['x-nod-push'] !== '1')
        return send(404, 'not found');
      let raw = '';
      for await (const chunk of request) {
        raw += chunk;
        if (raw.length > 262144) return send(413, 'too large');
      }
      const body = raw ? JSON.parse(raw) : {};
      if (path === '/nod-push/debug' && process.env.DEBUG_CLIENT === '1') {
        for (const line of (Array.isArray(body.lines) ? body.lines : []).slice(0, 400))
          console.log('DEBUG', String(line).slice(0, 500));
        return send(204);
      }
      if (path === '/nod-push/presence') {
        lastVisibleAt = body.visible ? Date.now() : 0;
        return send(204);
      }
      if (path === '/nod-push/subscribe') {
        if (typeof body.endpoint !== 'string' || !body.endpoint.startsWith('https://') || !body.keys?.p256dh || !body.keys?.auth)
          return send(400, 'bad subscription');
        const entry = { endpoint: body.endpoint, keys: { p256dh: body.keys.p256dh, auth: body.keys.auth } };
        if (!subscriptions.some((item) => item.endpoint === entry.endpoint)) {
          subscriptions.push(entry);
          await saveSubscriptions();
          log('subscrição nova', new URL(entry.endpoint).host);
        }
        return send(204);
      }
      return send(404, 'not found');
    } catch (error) {
      log('pedido falhou', path, error.message);
      send(500, 'error');
    }
  })
  .listen(PORT, () => log(`a ouvir em :${PORT}`));

// Estado já visto: id da última resposta de cada agente e ids das mensagens do Nod.
const seenBots = new Map();
const seenMain = new Set();
const seenApprovals = new Set();
let primed = false;

async function check() {
  const state = await nodJson('/api/state');
  const out = [];
  for (const bot of state.bots ?? []) {
    const id = bot.latestReply?.id ?? null;
    const before = seenBots.get(bot.id);
    seenBots.set(bot.id, id);
    if (!primed || !id || before === id) continue;
    if (bot.lastMessage?.from !== 'bot') continue;
    const needs = bot.status === 'needs_you';
    out.push({
      title: bot.name,
      body: preview(needs && bot.question ? bot.question : bot.lastMessage.text),
      priority: needs ? 4 : 3,
      tag: `bot-${bot.id}`,
      path: `bot/${bot.id}`,
    });
  }
  for (const message of state.messages ?? []) {
    if (message.role !== 'assistant') continue;
    const approvalKey = message.approval ? `${message.approval.id}` : null;
    if (approvalKey && message.approval.state === 'pending' && !seenApprovals.has(approvalKey)) {
      seenApprovals.add(approvalKey);
      if (primed)
        out.push({
          title: `${message.speakerName || 'Nod'} precisa da tua aprovação`,
          body: preview(message.displayText || message.text),
          priority: 4,
          tags: ['warning'],
        });
      seenMain.add(message.id);
      continue;
    }
    if (seenMain.has(message.id)) continue;
    seenMain.add(message.id);
    if (!primed || message.botId) continue; // respostas de agentes já vêm pelo bloco de cima
    out.push({ title: message.speakerName || 'Nod', body: preview(message.displayText || message.text) });
  }
  if (!primed) log(`pronto: ${seenBots.size} agentes, ${seenMain.size} mensagens já vistas`);
  primed = true;
  for (const item of out) await push(item);
}

let timer;
let running = Promise.resolve();
function schedule(delay = DEBOUNCE_MS) {
  clearTimeout(timer);
  timer = setTimeout(() => {
    running = running.then(check).catch((error) => log('erro a ler o Nod:', error.message));
  }, delay);
}

async function listen() {
  let backoff = 1_000;
  for (;;) {
    try {
      const response = await nod('/api/events', { Accept: 'text/event-stream' });
      response.setTimeout?.(0);
      log('ligado ao /api/events');
      backoff = 1_000;
      const decoder = new TextDecoder();
      let buffer = '';
      response.socket?.setTimeout(0);
      for await (const chunk of response) {
        buffer += decoder.decode(chunk, { stream: true });
        let end;
        while ((end = buffer.indexOf('\n\n')) >= 0) {
          const frame = buffer.slice(0, end);
          buffer = buffer.slice(end + 2);
          const data = frame
            .split('\n')
            .filter((line) => line.startsWith('data:'))
            .map((line) => line.slice(5).trim())
            .join('');
          if (!data) continue;
          let event;
          try {
            event = JSON.parse(data);
          } catch {
            continue;
          }
          if (event.type === 'refresh' || (event.type === 'delta' && event.done)) schedule();
        }
      }
      log('stream terminou');
    } catch (error) {
      log('stream falhou:', error.message);
    }
    await new Promise((resolve) => setTimeout(resolve, backoff));
    backoff = Math.min(backoff * 2, 60_000);
  }
}

await loadKeys();
await check().catch((error) => log('primeira leitura falhou:', error.message));
setInterval(() => schedule(0), POLL_MS).unref?.();
listen();
