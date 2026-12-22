#!/usr/bin/env bash
# ponytail: stop-the-world snapshot. ~60s downtime buys a consistent copy of every
# DB (postgres, mongo, sqlite) with zero per-service dump logic, and stays correct
# for services added later. Move to live pg_dump/mongodump only if downtime bites.
#
# Restore: as root on a fresh host, tar xzf homelab-YYYY-MM-DD.tar.gz -C /
#          then `docker compose up -d` in each ~/homelab/<service> dir.
set -euo pipefail

OUT=$HOME/backups
RUNNING=""

# Runs on every exit: bring back what was stopped, then tell the phone if anything went wrong.
finish() {
	local rc=$? msg=""
	set +e
	trap - EXIT
	# ponytail: restart order is docker ps order, not dependency order. Apps retry, but a container
	# that shares another's network (nod-workspace) fails if it starts first, so a second pass starts
	# what failed. One level of dependency only; a chain of them would need a loop.
	if [ -n "$RUNNING" ]; then
		docker start $RUNNING >/dev/null || docker start $RUNNING >/dev/null || msg="Há contentores que não voltaram a arrancar."
	fi
	[ "$rc" -eq 0 ] || msg="Não há backup de hoje (erro $rc).${msg:+ $msg}"
	[ -n "$msg" ] || exit 0
	echo "$(date -Is) $msg"
	# ntfy was stopped too, so give it up to a minute to come back.
	for _ in $(seq 12); do
		NTFY_TOKEN=$(sed -n 's/^NTFY_NOD_TOKEN=//p' "$HOME/homelab/ntfy/.env") \
			docker exec -e NTFY_TOKEN ntfy ntfy publish --quiet --priority urgent --tags rotating_light \
			--title "Backup do arroz falhou" http://localhost:80/nod "$msg Ver ~/backups/backup.log" >/dev/null && break
		sleep 5
	done
	[ "$rc" -ne 0 ] || rc=1
	exit "$rc"
}
trap finish EXIT

mkdir -p "$OUT"

# ponytail: a new service binding a path outside the three roots gets named, not guessed at.
docker ps -q | xargs -r docker inspect -f \
  "{{range .Mounts}}{{if eq .Type \"bind\"}}{{println .Source}}{{end}}{{end}}" \
  | grep "^/" | grep -Ev "^(/home/bebaz/homelab|/etc/caddy)" \
  | grep -Ev "^(/proc|/sys|/var/log|/etc/(os-release|passwd|group|localtime)|/var/run/docker.sock|/)$" \
  | sort -u | sed "s/^/WARNING: not backed up: /" || true

# The tar image must be local before the stop: with adguard down the host has no DNS,
# so a pruned alpine meant 12 nights of stop/start with no backup (2026-11-08..19).
docker pull -q alpine >/dev/null || docker image inspect alpine >/dev/null

RUNNING=$(docker ps -q | tr "\n" " ")
docker stop $RUNNING >/dev/null

# ponytail: tar as root in a container - bebaz cannot read root-owned volume data and
# sudo wants a password, but the docker group already grants root.
docker run --rm -v /:/host:ro -v "$OUT:/out" alpine \
  tar czf "/out/homelab-$(date +%F).tar.gz" \
    --exclude="var/lib/docker/volumes/netdata_netdatacache" \
    --exclude="home/bebaz/homelab/homepage/config/logs" \
    -C /host home/bebaz/homelab var/lib/docker/volumes etc/caddy

# Keep the 2 newest (names sort by date). Runs only after a successful tar (set -e).
ls -1 "$OUT"/homelab-*.tar.gz | sort -r | tail -n +3 | xargs -r rm -f
