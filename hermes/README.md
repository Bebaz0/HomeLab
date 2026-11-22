# Hermes Agent

[Hermes Agent](https://hermes-agent.nousresearch.com) on Telegram, running on the Claude
subscription (`claude-subscription-directsdk` plugin). Dashboard on
`https://$TS_HOST:8451` (Tailscale only).

## Threat model

Assume Hermes gets compromised one day: a prompt injection in a web page or a
message, a bad plugin or skill. It can do anything Hermes itself can do. The goal
is that this never becomes root on arroz, and that the worst outcome can be undone.

```
Telegram ─► hermes  (uid 1000, no docker.sock, no ~/homelab, read-only code)
              ├─► internet                        allowed
              ├─► LAN, host, tailnet, *.homelab   dropped (firewall/agent-fw.nft)
              └─► agent-gw:8080                   the only door
                    ├─ /komodo  reads + Pull/Deploy/Restart stack, as a non-admin user
                    └─ /wud     GET only
GitHub ◄─ all repos, as you (read, PRs, push to main)
             └─► ~/homelab only via scripts/pull.sh, which you run and review
```

| Layer | What it stops |
|---|---|
| Container (`docker-compose.yml`) | No Docker socket, no host mounts except `data/`, root-owned code and `claude` binary, `no-new-privileges`, memory, CPU and PID limits |
| Firewall (`firewall/agent-fw.nft`) | `172.30.0.0/24` reaching any private, Tailscale or link-local address, or the host itself. The public internet stays open |
| `agent-gw` ([../agent-gw](../agent-gw)) | Allowlisted routes only. Holds the Komodo and WUD credentials, so Hermes never has them. Logs every call to `agent-gw/logs/agent-api.log` |
| Komodo user `hermes` | Not admin. Execute only on the stacks you choose |
| `scripts/pull.sh` | Nothing from GitHub reaches `~/homelab` without you reading it |

What stays root-equivalent, so Hermes must never get it: the Docker socket (WUD,
Komodo periphery), Komodo Write or Terminal permissions, Execute on a stack that
mounts the socket, SSH or sudo on arroz, and **unreviewed code in `~/homelab`**.

**The human gate is `scripts/pull.sh`.** The GitHub token is yours, so Hermes can
push to `main` and GitHub can't tell it apart from you. Code in `~/homelab` runs on
the host as bebaz (docker and sudo groups): insta-bot every ~5 min, `backup.sh`
nightly, and every compose Komodo deploys. So:

- Never `git pull` in `~/homelab` and never put a pull on a timer. Use `scripts/pull.sh`.
- `pull.sh` lists every commit not signed with your SSH key, flags the paths that run on the host, and flags the compose lines that hand a container the host (`docker.sock`, `privileged`, `network_mode: host`, `/` mounts...). It only fast-forwards after you say yes.
- Sign your own commits (see the top of `pull.sh`) so it only shows you the others.

Outside arroz, the token can still leak your private repos, or change code that an
existing CI deploys somewhere else. It has no Workflows, Webhooks or Admin access.

## Setup

1. **Network** (once): `docker network create --subnet 172.30.0.0/24 agent`
2. **Firewall** (root, from the repo root). Installed as root-owned copies, because the repo is writable by whatever merges into it:
   ```sh
   sudo install -m 644 hermes/firewall/agent-fw.nft /etc/agent-fw.nft
   sudo install -m 644 hermes/firewall/agent-fw.service /etc/systemd/system/
   sudo systemctl daemon-reload && sudo systemctl enable --now agent-fw
   ```
   After editing the rules, run the same `install` again, then `sudo systemctl reload agent-fw`.
3. **Komodo user:** in Komodo, open Settings, then Users, and create a Service User named `hermes`, not admin.
   - Create an API key for it.
   - Give it **Read** on all resources.
   - Give it **Execute** only on stacks that do not mount `/var/run/docker.sock`. Never give it Execute on `wud` or `komodo`.
   - Never give it Write or Terminal.
   - Put the key and secret in `agent-gw/.env`.
4. **WUD:** `printf '%s' 'user:password' | base64` goes into `WUD_BASIC_AUTH` in `agent-gw/.env`.
5. **GitHub:**
   - Create a fine-grained token on All repositories.
     - Read/write: Contents, Pull requests, Issues.
     - Read: Metadata.
     - **No access** to everything else, Workflows and Webhooks above all.
   - Put it in `GITHUB_TOKEN` in `hermes/.env`.
   - On `HomeLab`, add a ruleset that blocks force pushes on `main`. This keeps the history `pull.sh` reviews from being rewritten.
6. `docker compose up -d --force-recreate` in `agent-gw/` and here. A plain `restart` does not reload `.env`.

The skill in `skills/homelab/` tells Hermes how to use all this. Copy it into
`data/skills/devops/homelab/` after editing it.

## Kill switch

- Stop it: `docker stop hermes`, or stop it from Komodo.
- Then rotate, in this order:
  1. the Komodo API key;
  2. the GitHub token;
  3. the Telegram bot token (in @BotFather, `/revoke`);
  4. `claude setup-token`.
- Check `agent-gw/logs/agent-api.log` and the open PRs to see what it did.
- `data/` holds everything Hermes can change (config, plugins, skills, memories). Restore it from a backup taken before the incident. Do not trust it as it is.

## Backups

`scripts/backup.sh` covers `data/`, but writes to `~/backups` on the same disk.
For "something wrecked arroz", keep a copy off the machine (restic to B2, another
PC or a USB disk).
