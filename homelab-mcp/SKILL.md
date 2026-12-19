---
name: homelab-update
description: Check and safely update the Docker services on the arroz homelab through the "Homelab (arroz)" app (Komodo + What's Up Docker). Use when the user says "update the homelab", "check wud", "atualiza os containers", "update everything on arroz", "o que está desatualizado", or asks about pending container updates on arroz.
---

# Homelab update (arroz)

You reach arroz only through the **Homelab (arroz)** app. Its tools:

- `image_updates`: what WUD says is outdated (container, current, proposed, `kind` = digest or tag, `semver` = patch / minor / major / prerelease).
- `list_stacks`: every Komodo stack, its state, and its services' images.
- `pull_stack`, `deploy_stack`, `restart_stack`: Komodo PullStack / DeployStack / RestartStack on one stack.

You cannot edit compose files, run commands on the host, dump databases or touch Docker directly. The app refuses to touch the `komodo` stack; report that, don't work around it.

## 1. See what is pending

Call `image_updates` and `list_stacks`. Map each container to its stack (a stack's services list its images). Note any stack that isn't `running` before you start.

## 2. Sort every update into one of three piles

**Apply now** (only these can be done from here):
- a `digest` update of an image whose tag floats (`latest`, `2`, `2.11-alpine`...), for a stateless app

**Needs a tag bump** (pinned version in the stack's compose file):
- patch and minor updates of stateless apps, and majors after reading the release notes
- you can't change the file: list them with the exact `image:` line to change, and, if GitHub is connected, open a PR on `Bebaz0/HomeLab` that changes only those lines. The owner merges it, runs `scripts/pull.sh` on arroz, then asks you to deploy.

**Do not apply** (say why):
- anything with a database or its own data format (postgres, postgis, mariadb, mongo, redis/valkey, couchdb, paperless, vaultwarden...): it needs a dump first, which only the owner can do
- beta, rc, alpha, nightly, `master`, `edge` tags, and cross-flavor tags (alpine to trixie, a different variant)
- `wud`, `caddy` and `adguard` unless the owner asks for that one: a bad deploy takes the dashboard, the proxy or DNS down

Show the three piles as a table before changing anything.

## 3. Apply, one stack at a time

1. `pull_stack`, then `deploy_stack` for that stack.
2. `list_stacks` again: the stack must be `running`, with the same number of services as before.
3. If it isn't, stop: don't try other versions. Tell the owner which stack, and that rolling back needs the old tag on arroz.

Never deploy more than one stack at once, and stop the whole run at the first failure.

## Report

Table: service, from -> to, result (updated / PR opened / skipped / failed) and a one-line reason for every skip. Then what the owner has to do by hand: merge the PR and run `pull.sh`, database dumps for the skipped ones.
