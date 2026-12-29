#!/usr/bin/env bash
# Copy AdGuard's settings from arroz to the Pi when they change, from cron:
#   3-59/5 * * * * /home/bebaz/homelab/scripts/adguard-sync.sh >> /home/bebaz/backups/adguard-sync.log 2>&1
#
# Both answer DNS for the tailnet, so they must give the same answers. Always edit
# the one on arroz: changes made on the Pi are overwritten.
# The SSH key can only run pi/adguard/import.sh on the Pi, see pi/README.md.
set -euo pipefail

cd "$(dirname "$0")/.."
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/adguard-sync.lock"
flock -n 9 || exit 0

state=~/.local/state/adguard-sync
mkdir -p "$state"

fail() {
	echo "$(date -Is) $1" >&2
	[ -e "$state/failed" ] && exit 1   # one alert per problem, not one every 5 minutes
	touch "$state/failed"
	url=$(sed -n 's/^NTFY_NOD_URL=//p' ntfy/.env)
	[ -z "$url" ] || sed -n 's/^NTFY_NOD_TOKEN=\(.*\)/header = "Authorization: Bearer \1"/p' ntfy/.env |
		curl -fsS -m 20 -o /dev/null -K - -H "Title: AdGuard" --data-raw "$1" "$url/nod" || true
	exit 1
}

conf=$(docker exec adguard cat /opt/adguardhome/conf/AdGuardHome.yaml) || fail "nao consegui ler a config do arroz"
hash=$(sha256sum <<<"$conf")
[ "$hash" = "$(cat "$state/hash" 2>/dev/null)" ] && exit 0

ssh -i ~/.ssh/id_ed25519_adguard_sync -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 bebaz@pi <<<"$conf" ||
	fail "o Pi nao aceitou a config do AdGuard"

pi=$(tailscale ip -4 pi)
for _ in 1 2 3 4 5; do
	sleep 3
	if [ -n "$(dig +short +time=2 +tries=1 example.com "@$pi")" ]; then
		echo "$hash" >"$state/hash"
		rm -f "$state/failed"
		echo "$(date -Is) config copiada para o Pi"
		exit 0
	fi
done
fail "o AdGuard do Pi nao responde depois da copia"
