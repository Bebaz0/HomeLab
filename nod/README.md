# Nod

[Nod](https://nod.n8n.io) (n8n's personal agent), self-hosted, on the Claude plan
through Claude Code. Web UI on `https://$TS_HOST:8452` (Tailscale only), behind its
own access token (`NOD_AUTH_TOKEN` in `.env`).

## Layout

The source lives in `~/homelab/nod/src` (a clone of `n8n-io/nod`, built locally: there is no
published image). This folder holds only what is ours, and `~/homelab/nod/src/deployment/self-host`
links to it:

| File | What |
|---|---|
| `.env` | Nod's secrets (`NOD_AUTH_TOKEN`, `NOD_VAULT_KEY`, Postgres). Here so `backup.sh` keeps it: without `NOD_VAULT_KEY` the saved credentials can't be decrypted |
| `compose.override.yaml` | Claude Code server image, `agent` network, no host port |
| `Dockerfile.claude` | `nod-server:local` + Claude Code |
| `nod-claude-plan.patch` | Lifts the "desktop app only" gate on Claude plan sign-in (2 UI checks, 1 server check) |

## Network

```
Tailscale ─► caddy :8452 ─► agent-gw :4310 ─► nod-server (agent net)
nod-server, nod-browser  ── agent-fw: internet yes; LAN, host, tailnet, other containers no
nod-browser (172.30.0.253) ── refused by agent-gw, so web pages can't use the :8080 door
nod-workspace            ── Nod's own firewall (NET_ADMIN sidecar): no private addresses
runtime                  ── the only Docker socket; docker-proxy.mjs allows only exec/inspect
                            on the workspace and browser containers
```

## Claude login

Lives in the `claude-home` volume (`/home/node` in the server). To sign in again:

```sh
docker exec -it nod-server-1 claude auth login --claudeai
```

Then in Nod: Settings, Models, Anthropic, Sign in with Claude.

## Update

Check the disk first: a full build takes ~12 GB of build cache for a while.

```sh
df -h /                       # want 15 GB+ free
cd ~/homelab/nod/src && git checkout -- . && git pull --ff-only
git apply ~/homelab/nod/nod-claude-plan.patch   # if it fails, the gates moved: redo by hand
cd deployment/self-host
docker compose -f compose.yaml --env-file .env build
docker build -f Dockerfile.claude -t nod-server:claude .
docker compose -f compose.yaml -f compose.override.yaml --env-file .env up -d --wait
docker builder prune -af
```

`git checkout -- .` leaves the symlinks (`.env`, override, `Dockerfile.claude`), which are untracked.
