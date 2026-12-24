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
| `.env` | Nod's secrets (`NOD_AUTH_TOKEN`, `NOD_VAULT_KEY`, Postgres). Here so the [backup](../scripts/backup/) keeps it: without `NOD_VAULT_KEY` the saved credentials can't be decrypted |
| `compose.override.yaml` | Claude Code server image, `agent` network, no host port |
| `Dockerfile.claude` | `nod-server:local` + Claude Code |
| `nod-claude-plan.patch` | Lifts the "desktop app only" gate on Claude plan sign-in (2 UI checks, 1 server check) |
| `patches/*.patch` | Our other source changes, applied in name order after the one above. `0001`: installable web app (PWA) and collapsible assistants row on mobile. `0002`: loads the Web Push client served by `../nod-notify`. `0003`: the chat keeps its scroll position (upstream #2402). `0004`: on iOS, the chat goes back to the bottom when the list jumps up by more than a screen with no touch. `0005`: adds Claude Opus 5.6 and Sonnet 5.6 to the model list; drop it once upstream has them |

## Network

```
Tailscale ─► caddy :8452 ─► agent-gw :4310 ─► nod-server (agent net)
nod-server, nod-browser  ── agent-fw: internet yes; LAN, host, tailnet, other containers no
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
(
set -e                        # stop at the first failure
cd ~/homelab/nod/src
git reset --hard && git clean -fd public src   # drops our patches, reapplied below
git pull --ff-only
for p in ~/homelab/nod/nod-claude-plan.patch ~/homelab/nod/patches/*.patch; do
  git apply --3way "$p"       # if it fails, upstream moved: redo that patch by hand
done
cd deployment/self-host
docker tag nod-server:claude nod-server:claude-prev   # for rollback
docker compose -f compose.yaml --env-file .env build
docker build -t nod-server:claude - < Dockerfile.claude   # stdin: -f fails on the symlink
docker compose -f compose.yaml -f compose.override.yaml --env-file .env up -d --wait
)
docker builder prune -af
```

Both patch sources are needed: without `nod-claude-plan.patch`, signing in with Claude stops working.
Any new change to the source must be saved as a patch file, or the next update erases it.
The reset and clean leave the symlinks (`.env`, override, `Dockerfile.claude`), which are untracked.

### New Claude models

Nod shows a model only if both its catalog (`0005`) and Claude Code list it. Claude Code needs a
version that knows the model (rebuild `nod-server:claude`), and it caches the account's list. If a new
model is missing, refresh that cache, then use Settings, Models, Reload models:

```sh
docker exec nod-server-1 claude -p --model claude-opus-5-6 --tools "" --no-session-persistence "Reply with only: ok"
```

### Roll back

```sh
cd ~/homelab/nod/src/deployment/self-host
docker tag nod-server:claude-prev nod-server:claude
docker compose -f compose.yaml -f compose.override.yaml --env-file .env up -d --wait
```

This restores the server image only, not the database.
