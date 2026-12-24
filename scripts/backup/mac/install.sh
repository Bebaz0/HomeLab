#!/bin/bash
# Install the pull on the Mac. No sudo. Run it from a checkout:
#   scripts/backup/mac/install.sh                      copy to ~/backups/arroz-restic
#   scripts/backup/mac/install.sh "/Volumes/KINGSTON"  copy to that disk, whenever it is connected
set -euo pipefail
cd "$(dirname "$0")"
label=homelab.backup-pull
bin=$HOME/.local/bin/homelab-backup-pull.sh
plist=$HOME/Library/LaunchAgents/$label.plist
uuid=
if [ $# -gt 0 ]; then
	uuid=$(diskutil info -plist "$1" | plutil -extract VolumeUUID raw -o - -)
	[[ $uuid =~ ^[0-9A-Fa-f-]{36}$ ]] || { echo "Não encontrei o UUID do disco $1." >&2; exit 1; }
	[ -w "$1" ] || { echo "Não consigo escrever em $1." >&2; exit 1; }
fi
mkdir -p "${bin%/*}" "${plist%/*}" "$HOME/Library/Logs"
install -m 755 homelab-backup-pull.sh "$bin"
cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>Label</key><string>$label</string>
	<key>ProgramArguments</key><array><string>/bin/bash</string><string>$bin</string></array>
	<key>EnvironmentVariables</key><dict><key>VOLUME_UUID</key><string>$uuid</string></dict>
	<key>StartOnMount</key><true/>
	<key>StartInterval</key><integer>3600</integer>
	<key>RunAtLoad</key><true/>
	<key>ProcessType</key><string>Background</string>
	<key>StandardOutPath</key><string>$HOME/Library/Logs/homelab-backup-pull.log</string>
	<key>StandardErrorPath</key><string>$HOME/Library/Logs/homelab-backup-pull.log</string>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Instalado. Log: ~/Library/Logs/homelab-backup-pull.log"
