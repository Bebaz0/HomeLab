#!/usr/bin/env bash
# Install or update the backup system: sudo ~/homelab/scripts/backup/install.sh
# Copies everything to root-owned paths, so a git pull never changes what runs as root.
# The first time, it also makes the first backup and tests a restore.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Corre com sudo." >&2; exit 1; }
cd "$(dirname "$0")"

command -v restic >/dev/null || { apt-get update -qq; apt-get install -y -qq restic; }

vgs ubuntu-vg >/dev/null
[ "$(vgs --noheadings --units g --nosuffix -o vg_free ubuntu-vg | tr -d ' ' | cut -d. -f1)" -ge 20 ] ||
	{ echo "O volume group não tem 20 GB livres para o snapshot." >&2; exit 1; }

install -d -m 700 /etc/homelab-backup /var/lib/homelab-backup /var/cache/restic
install -m 600 excludes /etc/homelab-backup/excludes
install -m 755 homelab-backup /usr/local/sbin/homelab-backup
install -m 644 ./*.service ./*.timer /etc/systemd/system/

new=0
if [ ! -s /etc/homelab-backup/password ]; then
	(umask 077; openssl rand -hex 24 >/etc/homelab-backup/password)
	new=1
fi
if [ ! -f /var/backups/restic/config ]; then
	RESTIC_PASSWORD_FILE=/etc/homelab-backup/password restic -r /var/backups/restic init
fi

systemctl daemon-reload
systemctl enable --now homelab-backup.timer homelab-backup-verify.timer homelab-backup-age.timer

if [ "$new" = 1 ]; then
	cat <<-EOF

		============================================================
		Password dos backups. Sem ela, nenhuma cópia abre:

		    $(cat /etc/homelab-backup/password)

		Guarda-a FORA do arroz e fora do Vaultwarden (papel, ou o
		porta-chaves do iPhone), porque o Vaultwarden está no backup.
		============================================================

	EOF
	read -r -p "Carrega em Enter quando a tiveres guardada. "
fi

if [ ! -f /var/lib/homelab-backup/last-verify ]; then
	echo "Primeiro backup e teste de restauro. Os serviços continuam ligados; leva uns minutos."
	{ systemctl start homelab-backup.service && systemctl start homelab-backup-verify.service; } ||
		{ journalctl -u 'homelab-backup*' -n 30 --no-pager; exit 1; }
	journalctl -u homelab-backup-verify.service -n 20 --no-pager -o cat
fi
echo "Pronto."
