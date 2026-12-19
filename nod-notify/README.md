# nod-notify

Notificações push do Nod no iPhone, com o nome do agente e uma pré-visualização, e só quando o Nod não está visível.

- Lê `GET /api/events` (SSE) do Nod com `Authorization: Bearer $NOD_AUTH_TOKEN` e o `Host` do `NOD_PUBLIC_URL`; em cada mudança relê `/api/state`.
- Envia **Web Push** (VAPID) para as subscrições da PWA; tocar abre a PWA no chat certo. Sem subscrições, usa o ntfy.
- Serve `/nod-push/*` (sw.js, client.js, key, subscribe, presence) na origem do Nod, via Caddy. Autenticação = cookie `nod-access-*` do próprio Nod.
- O Nod carrega `/nod-push/client.js` através do patch `~/homelab/nod/patches/0002-nod-push-client.patch`.

Caddy, dentro do site `:8452`, antes do proxy do Nod:

    handle /nod-push/* {
        reverse_proxy nod-notify:8080
    }

Dados em `./data` (chaves VAPID e subscrições): gitignored, incluir no backup. Se as chaves VAPID mudarem, as subscrições deixam de funcionar e a PWA volta a subscrever no próximo toque.
