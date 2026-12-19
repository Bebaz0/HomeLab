#!/usr/bin/env bash
# Paste Your Spotify's public token (or the whole share link) and restart homelab-mcp with it.
set -euo pipefail
cd "$(dirname "$0")"
read -rsp "Cola o token do Your Spotify e carrega Enter: " t; echo
t=${t##*token=}; t=${t%%&*}
[[ $t =~ ^[A-Za-z0-9-]{8,}$ ]] || { echo "Isto nao parece um token."; exit 1; }
sed -i '/^YOUR_SPOTIFY_PUBLIC_TOKEN=/d' .env
echo "YOUR_SPOTIFY_PUBLIC_TOKEN=$t" >> .env
docker compose up -d
echo "Feito."
