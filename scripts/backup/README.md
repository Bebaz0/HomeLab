# Backups

Every night at 03:00 UTC, with every service still running:

1. **Dumps.** `pg_dumpall`, `mariadb-dump` or `mongodump` for each running database container. New ones are found by themselves.
2. **LVM snapshot.** A frozen view of the disk at one instant, so files and databases match. It takes a second and is removed right after.
3. **restic** backs up the snapshot: `~/homelab`, the Docker volumes, `/etc` and the dumps, encrypted, only what changed. Kept: 7 daily, 4 weekly, 6 monthly. [`excludes`](excludes) lists the few things that are left out.
4. **Copies.** The newest backup goes to Cloudflare R2 and replaces the previous one there, so R2 stays near 2 GB; ntfy warns at 8 GB. The Mac pulls the whole encrypted repository, history included, onto an external SSD whenever that is connected.

On the 1st of each month `homelab-backup verify` restores the newest backup (from R2, once it is set up), starts a copy of every database from it with no network, and checks every SQLite file. ntfy reports any failure, and any backup older than 26 hours.

| | |
|---|---|
| Install or update | `sudo ~/homelab/scripts/backup/install.sh` |
| Connect R2 | `sudo homelab-backup setup-r2` |
| Back up now | `sudo systemctl start homelab-backup` |
| Test a restore now | `sudo systemctl start homelab-backup-verify` |
| List backups | `sudo homelab-backup restic snapshots` |
| Log | `journalctl -u 'homelab-backup*'` |
| Mac copy | on the Mac, `scripts/backup/mac/install.sh "/Volumes/<disk>"`; without a disk it goes to `~/backups` |

## Restore

One file or folder, into `/tmp/restore`:

```bash
sudo homelab-backup restic restore latest --target /tmp/restore --include home/bebaz/homelab/vaultwarden
```

One database, from its dump:

```bash
sudo homelab-backup restic dump latest /var/backups/homelab-dumps/paperless-db.sql > paperless.sql
```

A new machine: install Docker and restic, then restore everything to `/` from R2 with the password that is kept **outside** arroz and Vaultwarden. Leave `/etc` out, and copy from it only what is needed.

```bash
export AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=... AWS_DEFAULT_REGION=auto
restic -r s3:https://<account>.r2.cloudflarestorage.com/<bucket> restore latest --target / --exclude /etc
```

Then `docker network create homelab` and `docker compose up -d` in each stack.
