#!/bin/bash
# Pull arroz's encrypted restic repository to this Mac, onto an external disk if one was chosen
# at install. launchd runs it hourly and whenever a disk is mounted. It copies at most about
# once a day, and only when the disk is connected and arroz can be reached.
set -euo pipefail
HOST=${HOST:-bebaz@arroz}
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30)

if [ -n "${VOLUME_UUID:-}" ]; then
	# By UUID, not by name: another disk with the same name is never written to, and
	# without the disk nothing lands in an empty folder under /Volumes.
	mount=$(diskutil info -plist "$VOLUME_UUID" 2>/dev/null | plutil -extract MountPoint raw -o - - 2>/dev/null) || exit 0
	[ -d "$mount" ] && [ "$mount" != / ] || exit 0
	DEST=$mount/arroz-restic
else
	DEST=${DEST:-$HOME/backups/arroz-restic}
fi

mkdir -p "$DEST"
[ -z "$(find "$DEST/.last-ok" -mmin -1200 2>/dev/null)" ] || exit 0
"${SSH[@]}" "$HOST" true 2>/dev/null || exit 0 # not on the network: next hour
# A copy taken while restic prunes could miss files, so wait for the next hour instead.
state=$("${SSH[@]}" "$HOST" systemctl show -p ActiveState --value homelab-backup.service)
[ "$state" = inactive ] || [ "$state" = failed ] || exit 0

# Repository files never change once written, so name and size are enough to compare. That also
# works on exFAT, which has no Unix permissions and coarse timestamps.
# New data first, old data removed last: an interrupted copy never loses a snapshot.
pull() { rsync -r --size-only "$@" --exclude .last-ok --exclude /locks -e "${SSH[*]}" "$HOST:/var/backups/restic/" "$DEST/"; }
pull
pull --delete
touch "$DEST/.last-ok"
"${SSH[@]}" "$HOST" touch backups/.mac-last-ok
echo "$(date '+%F %T') ok $(du -sh "$DEST" | cut -f1) $DEST"
