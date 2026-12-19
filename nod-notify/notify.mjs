import http from 'node:http';
import https from 'node:https';
// nod-notify: envia para o ntfy cada resposta nova do Nod e dos agentes.
// Sem dependências; Node >= 22.
const env = (name, fallback) => {
  const value = process.env[name] ?? fallback;
  if (value === undefined || value === '') throw new Error(`Falta ${name}`);
  return value;
};
const NOD_URL = env('NOD_URL').replace(/\/$/, ''); // ex.: http://nod-server:3000
const NOD_HOST = process.env.NOD_HOST || ''; // Host que o Nod aceita (NOD_PUBLIC_URL)
const NOD_TOKEN = env('NOD_AUTH_TOKEN');
const NTFY_URL = env('NTFY_URL'); // ex.: http://ntfy:80/nod
const NTFY_TOKEN = process.env.NTFY_TOKEN || '';
const CLICK_URL = process.env.CLICK_URL || '';
const PREVIEW_CHARS = Number(process.env.PREVIEW_CHARS || 240);
const POLL_MS = Number(process.env.POLL_MS || 60_000);
const DEBOUNCE_MS = Number(process.env.DEBOUNCE_MS || 2_500);
const DRY_RUN = process.env.DRY_RUN === '1';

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

async function push({ title, body, priority = 3, tags = [] }) {
  if (!body) return;
  if (DRY_RUN) return log('DRY', title, '|', body);
  // Publicação em JSON (aceita UTF-8 no título); NTFY_URL = http://ntfy:80/<tópico>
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

await check().catch((error) => log('primeira leitura falhou:', error.message));
setInterval(() => schedule(0), POLL_MS).unref?.();
listen();
