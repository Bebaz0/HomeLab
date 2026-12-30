# HomeLab

The config for my homelab: an old laptop and a Raspberry Pi running 22 self-hosted services for me and my family.

Each service is a Docker Compose stack in its own folder. I reach them on the home network or through Tailscale, with no ports open on the router.

## Machines

| Name | Hardware | Runs |
|---|---|---|
| arroz | Old laptop, Ubuntu Server LTS | Almost everything (the folders at the root of this repo) |
| pi | Raspberry Pi 5, 8 GB, running from an SD card | Uptime Kuma, a second AdGuard, a second ntfy and [Bago](pi/bago/) on a touch screen (the [`pi/`](pi/) folder) |

Both are always on.

I add another old laptop only when these two can't keep up.

## Services

| Service | What I use it for |
|---|---|
| **Infrastructure** | |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | DNS and ad blocking, on both machines |
| [Caddy](https://caddyserver.com) | Reverse proxy |
| [Homepage](https://gethomepage.dev) | Dashboard |
| [Komodo](https://komo.do) | Managing the stacks |
| [What's Up Docker](https://getwud.github.io/wud/) | Finding image updates |
| [Netdata](https://www.netdata.cloud) | Host and container metrics |
| [Uptime Kuma](https://github.com/louislam/uptime-kuma) | Checking from the Pi that arroz is up |
| [ntfy](https://ntfy.sh) | Notifications on my phone |
| **Family** | |
| [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | Passwords |
| [KitchenOwl](https://kitchenowl.org) | Shopping list and recipes |
| [Dawarich](https://dawarich.app) | Location history |
| [SparkyFitness](https://github.com/CodeWithCJ/SparkyFitness) | Nutrition and workouts |
| **Productivity** | |
| [Nod](https://nod.n8n.io) | AI agent, with [some changes of mine](#nod) |
| [Paperless-ngx](https://docs.paperless-ngx.com) | Scanned documents |
| [Obsidian LiveSync](https://github.com/vrtmrz/obsidian-livesync) | Syncing my notes |
| [Stirling PDF](https://www.stirlingpdf.com) | PDF tools |
| [ConvertX](https://github.com/C4illin/ConvertX) | File conversion |
| [Excalidraw](https://excalidraw.com) | Whiteboard |
| [PR Review](prreview/) | Checking my GitHub pull requests (I wrote it) |
| **Fun** | |
| [Your Spotify](https://github.com/Yooooomi/your_spotify) | Listening stats |
| [RomM](https://romm.app) | Retro games in the browser |
| [insta-bot](insta-bot/) | Answering game invites on Instagram (I wrote it) |

## How it works

- **Access:** almost every service has a plain HTTPS address on my domain, like `romm.<domain>`: 18 on arroz and 2 on the Pi. The names only resolve inside the tailnet: AdGuard answers with the machine's Tailscale address, and the Caddy there sends each name to its service. The older `*.homelab` names and the ports on arroz's Tailscale hostname still work.
- **DNS:** the tailnet has two DNS servers, AdGuard on arroz and AdGuard on the Pi, so names still resolve when arroz is down. I only change settings on arroz, and [a script](scripts/adguard-sync.sh) copies them to the Pi.
- **Public internet:** only my portfolio, [afonsolima.dev](https://afonsolima.dev), is public. It runs on arroz behind a Cloudflare Tunnel.
- **Databases:** almost all of them sit on a private network that only their own stack can reach. The exception is RomM's.
- **Updates:** when I merge a change that only bumps image versions, arroz [deploys it](scripts/auto-deploy.sh) within minutes. I review anything else by hand with [`pull.sh`](scripts/pull.sh).
- **Backups:** [every night](scripts/backup/), without stopping any service. Copies go to Cloudflare R2 and to an external SSD, and a restore is tested every month.
- **Alerts:** ntfy on arroz tells me about overload, crashed containers and failed backups.

## Things I wrote

**[PR Review](prreview/)** runs ruff, bandit and semgrep on the files changed in my open pull requests and publishes a report. Problems on the changed lines are listed apart from older ones.

**[insta-bot](insta-bot/)** watches an Instagram group chat and replies "bora" when a friend invites me to play League of Legends. It runs in the evening and has a small control panel.

**[Bago](pi/bago/)** is the dashboard on the Pi's 7 inch touch screen. It shows how arroz and the services are doing. This repo has only my configuration: the engine that draws it is mine too, and is still private.

## Nod

[Nod](https://github.com/n8n-io/nod) is made by n8n. I build it from source, and this repo has only what I added:

- [`nod/`](nod/): patches to sign in with a Claude plan on a server, install Nod as a phone app, fix chat scrolling on iOS and add newer Claude models.
- [`nod-notify/`](nod-notify/): notifications on my iPhone when Nod replies and isn't on screen.
- [`homelab-mcp/`](homelab-mcp/): lets Nod check, update and restart the stacks, without access to a shell or to Docker.
- [`agent-fw/`](agent-fw/) and [`agent-gw/`](agent-gw/): a firewall and a gateway that keep Nod off my home network.

## Running a stack

```bash
docker network create homelab   # only once
cd vaultwarden
cp .env.example .env            # then fill it in
docker compose up -d
```

Passwords, tokens and hostnames go in `.env`, which is not in the repo.

Caddy gets a wildcard certificate for the domain by itself, with the Cloudflare token in `caddy/.env`. For the older addresses with a port, set `TS_HOST` to arroz's Tailscale name: Caddy gets that certificate from Tailscale, and renews it too. The Pi has [its own steps](pi/README.md).
