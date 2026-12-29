#!/usr/bin/env bash
# Replace AdGuard's settings with the file on stdin. arroz runs this over SSH
# (scripts/adguard-sync.sh). A file AdGuard rejects changes nothing.
set -euo pipefail

cd "$(dirname "$0")"
image=$(docker inspect -f '{{.Config.Image}}' adguard)
tmp=$(mktemp -d)
# whatever fails, leave AdGuard running (starting it twice does nothing)
trap 'docker start adguard >/dev/null; sudo rm -rf "$tmp"' EXIT

head -c 1000000 >"$tmp/new.yaml"
grep -q '^schema_version:' "$tmp/new.yaml"   # the last lines arrived
cp "$tmp/new.yaml" "$tmp/check.yaml"         # the check may rewrite its file
docker run --rm --network none -v "$tmp:/t" "$image" --check-config -c /t/check.yaml -w /t >/dev/null

sudo cp -p conf/AdGuardHome.yaml "$tmp/old.yaml"
docker stop -t 10 adguard >/dev/null   # AdGuard writes its file again on exit
sudo cp "$tmp/new.yaml" conf/AdGuardHome.yaml
docker start adguard >/dev/null
sleep 3
if [ "$(docker inspect -f '{{.State.Running}} {{.RestartCount}}' adguard)" != "true 0" ]; then
	docker stop -t 10 adguard >/dev/null || true
	sudo cp "$tmp/old.yaml" conf/AdGuardHome.yaml
	docker start adguard >/dev/null
	echo "AdGuard did not start with the new settings, the old ones are back" >&2
	exit 1
fi
