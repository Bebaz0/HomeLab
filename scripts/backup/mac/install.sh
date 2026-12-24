#!/bin/bash
# Install the hourly pull on the Mac. No sudo. Run it from a checkout: scripts/backup/mac/install.sh
set -euo pipefail
cd "$(dirname "$0")"
label=homelab.backup-pull
bin=$HOME/.local/bin/homelab-backup-pull.sh
plist=$HOME/Library/LaunchAgents/$label.plist
mkdir -p "${bin%/*}" "${plist%/*}" "$HOME/Library/Logs"
install -m 755 homelab-backup-pull.sh "$bin"
cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>Label</key><string>$label</string>
	<key>ProgramArguments</key><array><string>/bin/bash</string><string>$bin</string></array>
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
