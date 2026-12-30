#!/usr/bin/env bash
# Run once. Asks for your password (for the iPhone app and the web UI), then
# creates `nod`, which can only publish to the topic `nod`; its token goes to .env
# (copy it to ntfy/.env on arroz too).
set -euo pipefail
cd "$(dirname "$0")"
grep -q "^NTFY_NOD_TOKEN=." .env && { echo "Already set up (.env has NTFY_NOD_TOKEN)."; exit 0; }

echo "Choose the password for the ntfy user \"afonso\":"
docker exec -it ntfy ntfy user add --ignore-exists --role=admin afonso
docker exec -e NTFY_PASSWORD="$(openssl rand -hex 24)" ntfy ntfy user add --ignore-exists nod
docker exec ntfy ntfy access nod nod write-only
token=$(docker exec ntfy ntfy token add --label=nod-notify nod 2>&1 | grep -o "tk_[a-z0-9]*" | head -1)
[ -n "$token" ] || { echo "No token created." >&2; exit 1; }
echo "NTFY_NOD_TOKEN=$token" >> .env

# check: the token publishes to `nod` and nowhere else
url="https://$(sed -n "s/^TS_HOST=//p" .env)"
code() { curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $token" -d "ntfy is ready" "$url/$1"; }
[ "$(code nod)" = 200 ] && [ "$(code other)" = 403 ] && echo "OK: test message sent to $url/nod"
