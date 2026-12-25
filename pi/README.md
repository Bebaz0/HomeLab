# pi

Stacks that run on the Raspberry Pi 5, not on arroz: the ones that must keep working when arroz is down.

| Stack | Address (tailnet only) |
|---|---|
| [ntfy](ntfy/) | `https://<pi>.<tailnet>.ts.net` |
| [Uptime Kuma](uptime-kuma/) | `https://<pi>.<tailnet>.ts.net:8443` |

The containers only listen on localhost. `tailscale serve` puts them on the tailnet over HTTPS and renews the certificate by itself.

```bash
git clone https://github.com/Bebaz0/HomeLab.git ~/homelab
docker network create homelab
cd ~/homelab/pi/ntfy && cp .env.example .env   # fill in, then: mkdir -p data && docker compose up -d
cd ../uptime-kuma && docker compose up -d
sudo tailscale serve --bg --https=443 http://127.0.0.1:2586
sudo tailscale serve --bg --https=8443 http://127.0.0.1:3001
```
