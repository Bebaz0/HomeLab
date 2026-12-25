#!/usr/bin/env bash
# Apply merged image-tag updates to ~/homelab, from cron:
#   2-59/5 * * * * /home/bebaz/homelab/scripts/auto-deploy.sh >> /home/bebaz/backups/auto-deploy.log 2>&1
#
# The one exception to "never pull from a timer" in pull.sh. It acts only when ALL new
# commits together do nothing but change the tag of images already in a
# <stack>/docker-compose.y(a)ml. Anything else is left for pull.sh, with one ntfy notice.
# So a bad merge can pick another version of the same image, never new code or mounts.
#
#   auto-deploy.sh --check FROM TO   print the stacks it would deploy, or why not
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE='^[[:space:]]*image:[[:space:]]*[a-z0-9][a-z0-9./_-]*:[A-Za-z0-9_][A-Za-z0-9._-]*$'

# Prints one compose file per line. Fails, with the reason on stderr, on anything but tag changes.
tag_only() {
	local old_mode new_mode status file old new
	while read -r old_mode new_mode _ _ status file; do
		[ "$status" = M ] && [ "$old_mode" = ":$new_mode" ] || { echo "$file: not a plain edit" >&2; return 1; }
		[[ $file =~ ^[a-z0-9-]+/docker-compose\.ya?ml$ ]] || { echo "$file: not a stack compose file" >&2; return 1; }
		# Komodo's database pair is version-locked, so it stays manual.
		[[ $file != komodo/* ]] || { echo "$file: komodo is updated by hand" >&2; return 1; }
		old=$(git diff --no-ext-diff -U0 "$1" "$2" -- "$file" | sed '1,/^+++ /d' | sed -n 's/^-//p')
		new=$(git diff --no-ext-diff -U0 "$1" "$2" -- "$file" | sed '1,/^+++ /d' | sed -n 's/^+//p')
		if printf '%s\n%s\n' "$old" "$new" | grep -Evq "$IMAGE" ||
			[ "$(sed 's/:[^:]*$//' <<<"$old")" != "$(sed 's/:[^:]*$//' <<<"$new")" ]; then
			echo "$file: changes more than image tags" >&2; return 1
		fi
		echo "$file"
	done < <(git diff --raw --no-renames "$1" "$2")
}

if [ "${1:-}" = --check ]; then tag_only "$2" "$3"; exit; fi

notify() {
	echo "$(date -Is) $1"
	# the header goes through stdin, so the token never shows up in ps
	sed -n 's/^NTFY_NOD_TOKEN=\(.*\)/header = "Authorization: Bearer \1"/p' ntfy/.env |
		curl -fsS -m 20 --retry 3 --retry-all-errors -o /dev/null -K - -H "Title: Deploy arroz" --data-raw "$1" \
			"$(sed -n 's/^NTFY_NOD_URL=//p' ntfy/.env)/nod" ||
		echo "ntfy failed" >&2
}

exec 9>.git/auto-deploy.lock
flock -n 9 || exit 0

git fetch --quiet origin main
from=$(git rev-parse HEAD) to=$(git rev-parse origin/main)
! git merge-base --is-ancestor "$to" "$from" || exit 0

hold() { # one notice per commit, not one every 5 minutes
	[ "$(cat .git/auto-deploy.held 2>/dev/null)" != "$to" ] || exit 0
	notify "Merge ${to:0:7} não aplicado: $1"
	echo "$to" >.git/auto-deploy.held
	exit 0
}

[ "$(git symbolic-ref --short HEAD)" = main ] || hold "o checkout não está no main"
git merge-base --is-ancestor "$from" "$to" || hold "há commits locais ou houve force-push"
files=$(tag_only "$from" "$to" 2>&1) || hold "${files##*$'\n'}. Corre scripts/pull.sh"
[ "$(df --output=avail -BG / | tail -1 | tr -dc 0-9)" -ge 5 ] || hold "menos de 5 GB livres no disco"
git merge --ff-only --quiet "$to" || hold "o git recusou o fast-forward"

# ponytail: no automatic rollback, an app may already have migrated its database.
# Add one per stack only if a failed update proves it is worth it.
ok='' bad=''
for f in $files; do
	s=${f%%/*}
	if docker compose -f "$f" pull --quiet && docker compose -f "$f" up -d --wait --wait-timeout 300; then
		ok="$ok $s"
	else
		bad="$bad $s"
	fi
done </dev/null
notify "${to:0:7}${ok:+ atualizado:$ok.}${bad:+ FALHOU:$bad.}"
