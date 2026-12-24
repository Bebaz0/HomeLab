#!/bin/bash
# Pull arroz's encrypted restic repository to this Mac. launchd runs it hourly and it copies
# at most about once a day, so it catches up whenever the Mac is awake and can reach arroz.
set -euo pipefail
HOST=${HOST:-bebaz@arroz}
DEST=${DEST:-$HOME/backups/arroz-restic}
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30)

mkdir -p "$DEST"
[ -z "$(find "$DEST/.last-ok" -mmin -1200 2>/dev/null)" ] || exit 0
"${SSH[@]}" "$HOST" true 2>/dev/null || exit 0 # not on the network: next hour
# A copy taken while restic prunes could miss files, so wait for the next hour instead.
state=$("${SSH[@]}" "$HOST" systemctl show -p ActiveState --value homelab-backup.service)
[ "$state" = inactive ] || [ "$state" = failed ] || exit 0

# New data first, old data removed last: an interrupted copy never loses a snapshot.
rsync -a --exclude .last-ok --exclude /locks -e "${SSH[*]}" "$HOST:/var/backups/restic/" "$DEST/"
rsync -a --delete --exclude .last-ok --exclude /locks -e "${SSH[*]}" "$HOST:/var/backups/restic/" "$DEST/"
touch "$DEST/.last-ok"
"${SSH[@]}" "$HOST" touch backups/.mac-last-ok
echo "$(date '+%F %T') ok $(du -sh "$DEST" | cut -f1)"
