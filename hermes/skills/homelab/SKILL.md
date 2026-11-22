---
name: homelab
description: "Bebaz's homelab on arroz: check stacks and image updates (Komodo, WUD) through agent-gw, and change compose files by pull request."
version: 1.0.0
author: bebaz
platforms: [linux]
metadata:
  hermes:
    tags: [homelab, komodo, wud, docker, gitops]
---

# Homelab (arroz)

You run in a sandbox. The LAN, the host and the tailnet are blocked. Your only way
into the homelab is `http://agent-gw:8080`. It adds the credentials for you, so
never send any. A 403 from agent-gw means the action is not allowed: do not try
to work around it. Tell Bebaz instead.

## Komodo (stacks)

Every call is a `POST` with a JSON body of params:

```sh
curl -s -X POST http://agent-gw:8080/komodo/read/ListStacks -H 'content-type: application/json' -d '{}'
curl -s -X POST http://agent-gw:8080/komodo/read/GetStack   -H 'content-type: application/json' -d '{"stack":"<name>"}'
```

- Reads: anything under `/komodo/read/<Request>` (`ListStacks`, `GetStack`, `ListStackServices`, `GetStackLog`, `ListUpdates`, ...).
- Actions: only `/komodo/execute/PullStack`, `DeployStack`, `DeployStackIfChanged` and `RestartStack`, body `{"stack":"<name>"}`. Each stack needs Bebaz's permission in Komodo too.
- Before you deploy or restart, ask Bebaz on Telegram and say which stack and why.

## WUD (image updates)

```sh
curl -s http://agent-gw:8080/wud/api/containers
```

`updateAvailable: true` marks a container with a newer image. `result.tag` is the new tag.

## GitHub: all of Bebaz's repos

`$GITHUB_TOKEN` acts as Bebaz (account `Bebaz0`): read every repo, push branches,
open PRs, and push to `main` when that is the right call. It cannot touch
workflows, settings or secrets.

- Prefer a PR. Push straight to `main` only for small, obvious fixes, or when Bebaz asks.
- Every time you push to any `main` or open a PR, tell Bebaz on Telegram: repo, what changed, and the link.
- Commit as `hermes` (`-c user.name=hermes -c user.email=hermes@arroz`). Never as Bebaz.
- Never commit secrets. Many of these repos are public.
- List repos: `curl -s -H "Authorization: Bearer $GITHUB_TOKEN" 'https://api.github.com/user/repos?per_page=100&affiliation=owner'`

### The HomeLab repo

`Bebaz0/HomeLab` is what runs on arroz. Nothing you push reaches the host until Bebaz
reviews it with `scripts/pull.sh` on arroz, so the PR body (or your Telegram message)
must say plainly what changed and why.

```sh
[ -d /opt/data/work/HomeLab ] || git clone https://x-access-token:$GITHUB_TOKEN@github.com/Bebaz0/HomeLab.git /opt/data/work/HomeLab
git -C /opt/data/work/HomeLab fetch origin
git -C /opt/data/work/HomeLab checkout -B hermes/<topic> origin/main
# edit, then:
git -C /opt/data/work/HomeLab -c user.name=hermes -c user.email=hermes@arroz commit -am "<service>: <change>"
git -C /opt/data/work/HomeLab push -u origin hermes/<topic>
curl -s -X POST https://api.github.com/repos/Bebaz0/HomeLab/pulls \
  -H "Authorization: Bearer $GITHUB_TOKEN" -H 'Accept: application/vnd.github+json' \
  -d '{"title":"<title>","head":"hermes/<topic>","base":"main","body":"<what changed, why, release notes link>"}'
```

- One service per PR. A version bump changes only the `image:` tag, and the PR body links to the release notes.
- Name any breaking change from the release notes in the PR body.
- After the change is on `main`, Bebaz has to run `scripts/pull.sh` on arroz before a Komodo deploy picks it up. Ask Bebaz to do it, then deploy.
- Never touch `hermes/`, `agent-gw/`, `caddy/`, `komodo/` or `wud/`. Never add `privileged`, `docker.sock`, host paths outside the service folder, `network_mode: host`, `cap_add` or `pid: host`. If a change needs any of these, explain it to Bebaz instead of opening the PR.
