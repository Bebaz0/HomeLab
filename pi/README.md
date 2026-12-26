# pi

Stacks that run on the Raspberry Pi 5, not on arroz. The Pi is not always on, so nothing on arroz depends on it.

| Stack | Address (tailnet only) |
|---|---|
| [ntfy](ntfy/) | `https://<pi>.<tailnet>.ts.net` |
| [Uptime Kuma](uptime-kuma/) | `https://kuma.<domain>` |
| [AdGuard](adguard/) | `https://adguard-pi.<domain>` |
| [Caddy](caddy/) | sends each name to its container |

## How a name gets here

1. AdGuard on arroz, the tailnet's DNS server, answers `kuma.<domain>` with the Pi's Tailscale address. The name has no public DNS record.
2. `tailscale serve` passes port 443 to Caddy without opening the TLS. Containers only listen on localhost, except AdGuard's port 53.
3. Caddy picks the container by name. The certificate for `*.<domain>` comes from Let's Encrypt through a Cloudflare DNS record, so nothing has to be reachable from the internet.

To add a service: a `handle` block in `caddy/Caddyfile`, a DNS rewrite in both AdGuards, then `docker compose up -d --force-recreate` in `caddy/`.

## Install

```bash
git clone https://github.com/Bebaz0/HomeLab.git ~/homelab
docker network create homelab
cd ~/homelab/pi/ntfy && cp .env.example .env   # fill in, then: mkdir -p data && docker compose up -d
cd ../uptime-kuma && docker compose up -d
cd ../adguard && docker compose up -d          # copy conf/AdGuardHome.yaml from arroz first

# let Caddy (uid 1000) ask tailscaled for the ntfy certificate
echo 'TS_PERMIT_CERT_UID=1000' | sudo tee -a /etc/default/tailscaled
sudo systemctl restart tailscaled
cd ../caddy && cp .env.example .env            # fill in, then: mkdir -p data && docker compose up -d --build
sudo tailscale serve --bg --tcp=443 tcp://127.0.0.1:4443
```

## AdGuard

It is a spare with a copy of arroz's settings, and no device uses it yet. Once the Pi is always on, add it as a second nameserver in Tailscale. Until then, changes made on arroz are not copied here.
