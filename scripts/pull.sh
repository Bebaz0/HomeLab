#!/usr/bin/env bash
# Review, then fast-forward ~/homelab to origin/main. Use this instead of `git pull`.
#
# Code in this checkout runs on the host as bebaz, and bebaz is in the docker and
# sudo groups (root-equivalent): insta-bot every ~5 min, backup.sh nightly, and
# any compose Komodo deploys. Hermes can push to GitHub as you, so GitHub cannot
# tell its commits from yours. This pull is where you see them.
# Never run it, or a plain `git pull`, from a timer.
# The one exception is auto-deploy.sh, which only applies image tag changes.
#
# Commits signed with your own SSH key are trusted and skipped. Everything else
# is shown: Hermes' commits, GitHub web merges, and any commit claiming to be you.
# To sign yours (optional):
#   git config gpg.format ssh
#   git config user.signingkey ~/.ssh/id_ed25519_github.pub
#   git config commit.gpgsign true
#   echo "$(git config user.email) $(cat ~/.ssh/id_ed25519_github.pub)" > ~/.ssh/allowed_signers
#   git config gpg.ssh.allowedSignersFile ~/.ssh/allowed_signers
set -euo pipefail

cd "$(dirname "$0")/.."
[ -t 0 ] || { echo "pull.sh needs a person at the terminal; it is not for timers." >&2; exit 1; }

REMOTE=origin/main
# Paths whose code runs on the host or holds the sandbox together.
SENSITIVE='^(insta-bot|scripts|nod|agent-fw|agent-gw|homelab-mcp|caddy|komodo|wud|homelab-status-agent|\.github)/|\.(sh|service|timer)$'
# Compose options that hand a container the host.
DANGEROUS='docker\.sock|privileged|network_mode:[[:space:]]*"?host|pid:[[:space:]]*"?host|ipc:[[:space:]]*"?host|cap_add|devices:|security_opt:.*unconfined|^\+[[:space:]]*-[[:space:]]*"?/:'

git fetch --quiet origin main
if ! git merge-base --is-ancestor HEAD "$REMOTE"; then
	echo "HEAD is not an ancestor of $REMOTE (local commits or a force-push upstream). Sort it out by hand." >&2
	exit 1
fi
[ "$(git rev-list --count "HEAD..$REMOTE")" -eq 0 ] && { echo "Already up to date."; exit 0; }

trusted() {
	[ "$(git config --get gpg.format)" = ssh ] && [ -n "$(git config --get gpg.ssh.allowedSignersFile)" ] &&
		[ "$(git log -1 --format=%G? "$1")" = G ]
}

files=()
review=0
echo "New commits on $REMOTE:"
while read -r c; do
	if trusted "$c"; then
		echo "  ok      $(git log -1 --format='%h %s' "$c")"
		continue
	fi
	review=$((review + 1))
	echo "  REVIEW  $(git log -1 --format='%h %s  (author: %an, committer: %cn)' "$c")"
	while IFS= read -r f; do files+=("$f"); done < <(git diff --name-only "$c^1" "$c")
done < <(git rev-list --reverse "HEAD..$REMOTE")

if [ "$review" -eq 0 ]; then
	git merge --ff-only --quiet "$REMOTE"
	echo "All signed by you. Fast-forwarded."
	exit 0
fi

if [ "${#files[@]}" -gt 0 ]; then
	mapfile -t files < <(printf '%s\n' "${files[@]}" | sort -u)
	echo
	echo "Files changed by unsigned commits:"
	for f in "${files[@]}"; do
		if [[ $f =~ $SENSITIVE ]]; then echo "  !! $f   (runs on the host or guards the sandbox)"; else echo "     $f"; fi
	done

	hits=$(git diff "HEAD" "$REMOTE" -- "${files[@]}" | grep -E '^\+' | grep -v '^+++' | grep -E "$DANGEROUS" || true)
	if [ -n "$hits" ]; then
		echo
		echo "!! Added lines that can give a container the host:"
		printf '%s\n' "$hits" | sed 's/^/   /'
	fi

	echo
	read -r -p "Show the full diff of those files? [Y/n] " a
	[[ $a =~ ^[Nn] ]] || git diff "HEAD" "$REMOTE" -- "${files[@]}"
else
	echo
	echo "The unsigned commits change no files."
fi

read -r -p "Fast-forward ~/homelab to $REMOTE? [y/N] " a
if [[ $a =~ ^[Yy]$ ]]; then
	git merge --ff-only --quiet "$REMOTE"
	echo "Done. Deploy the changed stacks in Komodo as usual."
else
	echo "Nothing changed. To drop a bad commit: git revert it on GitHub, then run this again."
fi
