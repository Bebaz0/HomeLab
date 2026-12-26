<div align="center">

# 🍚 arroz — my homelab

**An old laptop and a Raspberry Pi, 22 self-hosted services, no port forwarding: remote access is Tailscale only.**

<p>
  <img src="https://img.shields.io/badge/Docker_Compose-2496ED?style=flat-square&logo=docker&logoColor=white" alt="Docker Compose">
  <img src="https://img.shields.io/badge/Caddy-1F88C0?style=flat-square&logo=caddy&logoColor=white" alt="Caddy">
  <img src="https://img.shields.io/badge/Tailscale-242424?style=flat-square&logo=tailscale&logoColor=white" alt="Tailscale">
  <img src="https://img.shields.io/badge/AdGuard_Home-68BC71?style=flat-square&logo=adguard&logoColor=white" alt="AdGuard Home">
  <img src="https://img.shields.io/badge/Komodo-2E3440?style=flat-square&logo=rust&logoColor=white" alt="Komodo">
  <img src="https://img.shields.io/badge/Raspberry_Pi_5-A22846?style=flat-square&logo=raspberrypi&logoColor=white" alt="Raspberry Pi 5">
  <img src="https://img.shields.io/badge/Python-3776AB?style=flat-square&logo=python&logoColor=white" alt="Python">
  <img src="https://img.shields.io/badge/services-22-8A2BE2?style=flat-square" alt="22 services">
</p>

</div>

This is the full config for my homelab: an old laptop running Ubuntu Server (hostname `arroz`, Portuguese for rice) and a Raspberry Pi 5 that watches over it. It runs the stuff my family and I actually use every day: passwords, shopping lists, fitness tracking, location history, Spotify stats, a retro game library. It also runs a couple of things I wrote myself.

Every service is a small Docker Compose stack in its own folder. On arroz they share one `homelab` network behind a single Caddy reverse proxy. None of them is exposed to the public internet; the only public thing arroz hosts is my portfolio, [afonsolima.dev](https://afonsolima.dev), through a Cloudflare Tunnel. At home I reach everything through local DNS names, and away from home I go through Tailscale.

## Machines

| | Hardware | What it runs |
|---|---|---|
| **arroz** | Old laptop, Ubuntu Server LTS | Almost everything: the stacks at the root of this repo |
| **pi** | Raspberry Pi 5 (8 GB), Raspberry Pi OS Lite | What has to keep working when arroz is down: [Uptime Kuma](pi/uptime-kuma/) and [ntfy](pi/ntfy/), in [`pi/`](pi/) |

The idea is to give old laptops a second life as servers, and to add the next one only when the load asks for it.

## Architecture

- **Two ways in, one proxy.** Plain-HTTP `*.homelab` names for the LAN, resolved by AdGuard. Services that need HTTPS (Vaultwarden, the PWAs, OAuth callbacks) get their own port on the Tailscale hostname, using a real cert from `tailscale cert`.
- **Databases stay private.** Postgres, MariaDB, Mongo and Redis only live on per-stack internal networks. Only the frontends join `homelab`.
- **Watched from outside.** Uptime Kuma on the Pi checks arroz, its DNS and the main services. The Pi publishes its own stacks with `tailscale serve`, so it doesn't depend on arroz's proxy.
- **Ops:** [Homepage](homepage/) is the dashboard, [Komodo](komodo/) manages the stacks, [WUD](wud/) checks for image updates every morning, and [Netdata](netdata/) watches the host. Overuse, crashed containers, power cuts and failed backups reach my phone through ntfy ([alarms](netdata/health.d/arroz.conf)).
- **Updates by merge.** When a merge to `main` only bumps image tags, arroz [deploys it by itself](scripts/auto-deploy.sh) within minutes. Anything else waits until I review it with [`pull.sh`](scripts/pull.sh).

## Services

| | Service | What it does here |
|---|---|---|
| **Infra** | [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | Network-wide DNS, ad blocking and the `*.homelab` names |
| | [Caddy](https://caddyserver.com) | The one reverse proxy in front of everything |
| | [Homepage](https://gethomepage.dev) | Dashboard with live widgets for every service |
| | [Komodo](https://komo.do) | Web UI to deploy and manage the compose stacks |
| | [What's Up Docker](https://getwud.github.io/wud/) | Tells me when an image has a new version |
| | [Netdata](https://www.netdata.cloud) | Real-time host and container metrics |
| | [Uptime Kuma](https://github.com/louislam/uptime-kuma) | Uptime checks on arroz, from [the Pi](pi/) |
| **Family** | [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | Bitwarden-compatible password manager |
| | [KitchenOwl](https://kitchenowl.org) | Shared grocery list and recipes |
| | [Dawarich](https://dawarich.app) | Self-hosted Google Timeline replacement |
| | [SparkyFitness](https://github.com/CodeWithCJ/SparkyFitness) | Nutrition and workout tracking |
| **Productivity** | [ConvertX](https://github.com/C4illin/ConvertX) | Convert any file to any format |
| | [Stirling PDF](https://www.stirlingpdf.com) | Every PDF tool you'd ever need |
| | [Excalidraw](https://excalidraw.com) | Whiteboard and diagrams |
| | [Paperless-ngx](https://docs.paperless-ngx.com) | Scans, OCRs and indexes every paper document |
| | [Obsidian LiveSync](https://github.com/vrtmrz/obsidian-livesync) | CouchDB backend syncing my Obsidian vault across devices |
| | [Nod](https://nod.n8n.io) | n8n's personal agent, on my Claude plan, [with a few changes of mine](#-nod-with-my-changes) |
| | [ntfy](https://ntfy.sh) | Push notifications to my phone, [setup](pi/ntfy/setup-users.sh), runs on the Pi |
| | **[PR Review](prreview/)** ⭐ | *Custom:* static-analysis bot for my GitHub PRs |
| **Fun** | [Your Spotify](https://github.com/Yooooomi/your_spotify) | Spotify Wrapped, but all year round |
| | [RomM](https://romm.app) | Retro game library that plays in the browser |
| | **[insta-bot](insta-bot/)** ⭐ | *Custom:* answers League of Legends invites in the group chat |

## Things I built

### 🔍 [`prreview/`](prreview/): self-hosted PR reviewer
A Python service that polls GitHub for open PRs and mirrors each repo. It runs **ruff, bandit, semgrep** plus a raw syntax check (YAML/JSON/XML) on the files the PR changes, separates findings on the lines it actually touched from the rest, and publishes an HTML report at `prreview.homelab`. It remembers the head SHA of every PR, so each push is analysed exactly once. The GitHub token goes through `GIT_CONFIG_*` env vars, never argv or a stored remote URL, so it never shows up in `ps`.

### 🎮 [`insta-bot/`](insta-bot/): "bora" as a service
My friends invite each other to play LoL in an Instagram group chat, and this bot answers for me. It drives a real headful Chrome under Xvfb with Playwright and watches the thread with a DOM `MutationObserver`. When someone sends an invite ("siga jogar?", "alguém rankeds?", "flex?") it replies with a random "bora", with a global cooldown and accent-insensitive wildcard triggers. It runs as a systemd timer during evening hours only, and a League-themed control panel behind Caddy basic auth handles on/off, dry-run, schedule, triggers and replies, all live without a restart.

### 💾 [`scripts/backup/`](scripts/backup/): nightly backups with no downtime
Dumps every database, takes an LVM snapshot of the disk and backs it up with restic, encrypted and deduplicated, while everything keeps running. The newest copy also goes to Cloudflare R2, and my Mac pulls the full history. Once a month it restores a backup and starts every database from it, so I know it works. ntfy tells me if anything fails.

## 🤖 Nod, with my changes

[Nod](https://github.com/n8n-io/nod) is a personal AI agent made by n8n, not by me. I build it from source and keep only my changes here:

- **Patches** ([`nod/`](nod/)): signing in with a Claude plan on a server (upstream allows it only in the desktop app), an installable web app with a header that fits a phone, chat scroll fixes for iOS, and Claude Opus 5.6 and Sonnet 5.6 in the model list.
- **Push notifications** ([`nod-notify/`](nod-notify/)): a small Node service that sends Nod's replies to my iPhone with Web Push, only while Nod isn't on screen.
- **Homelab tools** ([`homelab-mcp/`](homelab-mcp/)): an MCP server that lets Nod see the stacks and pending updates, pull, deploy or restart a stack, and read my Spotify stats. It has no shell and no Docker socket.
- **A cage** ([`agent-fw/`](agent-fw/), [`agent-gw/`](agent-gw/)): firewall rules that give Nod the internet but not my LAN, the host or the tailnet, and a gateway as its only door to the rest.

## Secrets

Nothing sensitive lives in this repo:

- Every stack reads its credentials from a local `.env`, which is gitignored. Each one has a committed **`.env.example`** that lists the keys it needs.
- Machine-specific values (my tailnet hostname and Tailscale IP) are env vars too: `${TS_HOST}` in compose, `{$TS_HOST}` in the Caddyfile, `{{HOMEPAGE_VAR_TS_HOST}}` in Homepage.
- App data (`data/`, databases, Home Assistant config, logs) is gitignored.

## Layout

```
.
├── caddy/            Caddyfile + reverse proxy stack
├── <service>/        docker-compose.yml, .env.example, config (if any)
├── pi/               stacks that run on the Raspberry Pi
├── nod/              patches and overrides for Nod
├── nod-notify/       push notifications for Nod
├── homelab-mcp/      the tools Nod gets on the homelab
├── agent-fw/, agent-gw/   firewall and gateway around Nod
├── homepage/config/  dashboard: services, widgets, theme
├── prreview/         custom PR reviewer (Dockerfile + Python)
├── insta-bot/        custom Instagram bot (Python + systemd units + web panel)
└── scripts/          backups, auto-deploy, reviewed pull
```

## Running a stack

```bash
docker network create homelab          # once
cd vaultwarden
cp .env.example .env && $EDITOR .env
docker compose up -d
```

The stacks for the Pi have their own steps in [`pi/README.md`](pi/README.md).

For the Tailscale HTTPS ports on arroz, put the cert from `tailscale cert <host>` in `/etc/caddy/certs/` and set `TS_HOST` in `caddy/.env`.

---

<div align="center"><sub>Built and broken at home by <a href="https://github.com/Bebaz0">@Bebaz0</a>.</sub></div>
