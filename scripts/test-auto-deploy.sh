#!/usr/bin/env bash
# Checks what auto-deploy.sh accepts, in a throwaway repo.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cd "$t"; git init -q; git config user.email t@t; git config user.name t
mkdir scripts app komodo; cp "$here/auto-deploy.sh" scripts/
printf 'services:\n  a:\n    image: ghcr.io/x/a:1.0\n    restart: always\n  b:\n    image: redis:7\n' | tee app/docker-compose.yml >komodo/docker-compose.yml
echo x >app/run.sh
git add .; git commit -qm base; base=$(git rev-parse HEAD)
try() { # expected(0|1) name command
	git reset -q --hard "$base"; git clean -fdq; eval "$3"; git add -A; git commit -qm "$2"
	local r=0; scripts/auto-deploy.sh --check "$base" HEAD >/dev/null 2>&1 || r=1
	[ "$r" = "$1" ] || { echo "FAIL: $2"; exit 1; }; echo "ok: $2"
}
c=app/docker-compose.yml
ed() { sed "$1" "$c" >n; mv n "$c"; }
try 0 "one tag" 'ed s/a:1.0/a:1.1/'
try 0 "two tags" 'ed "s/a:1.0/a:1.1/;s/redis:7/redis:8/"'
try 1 "other image" 'ed s,x/a:1.0,evil/a:1.0,'
try 1 "other registry" 'ed s,ghcr.io/,evil.io/,'
try 1 "images swapped" 'ed "s,ghcr.io/x/a:1.0,TMP,;s,redis:7,ghcr.io/x/a:1.0,;s,TMP,redis:7,"'
try 1 "tag plus mount" 'ed s/a:1.0/a:1.1/; printf "    volumes: [/:/host]\n" >>$c'
try 1 "line that looks like a diff header" 'ed s/a:1.0/a:1.1/; echo "++ privileged: true" >>$c'
try 1 "restart policy" 'ed s/always/no/'
try 1 "script" 'echo y >app/run.sh'
try 1 "tag plus script" 'ed s/a:1.0/a:1.1/; echo y >app/run.sh'
try 1 "new stack" 'mkdir z; cp $c z/docker-compose.yml'
try 1 "deleted file" 'rm $c'
try 1 "mode change" 'ed s/a:1.0/a:1.1/; chmod +x $c'
try 1 "komodo" 'sed s/redis:7/redis:8/ $c >komodo/docker-compose.yml'
