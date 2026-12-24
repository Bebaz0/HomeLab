#!/bin/bash
# Install the pull on the Mac. No sudo. Run it from a checkout:
#   scripts/backup/mac/install.sh                      copy to ~/backups/arroz-restic
#   scripts/backup/mac/install.sh "/Volumes/KINGSTON"  copy to that disk, whenever it is connected
set -euo pipefail
cd "$(dirname "$0")"
label=homelab.backup-pull
bin=$HOME/.local/bin/homelab-backup-pull.sh
app="$HOME/Applications/Backup do arroz.app"
log=$HOME/Library/Logs/homelab-backup-pull.log
plist=$HOME/Library/LaunchAgents/$label.plist
uuid=
if [ $# -gt 0 ]; then
	uuid=$(diskutil info -plist "$1" | plutil -extract VolumeUUID raw -o - -)
	[[ $uuid =~ ^[0-9A-Fa-f-]{36}$ ]] || { echo "Não encontrei o UUID do disco $1." >&2; exit 1; }
	[ -w "$1" ] || { echo "Não consigo escrever em $1." >&2; exit 1; }
fi
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
mkdir -p "${bin%/*}" "${app%/*}" "${plist%/*}" "${log%/*}"
install -m 755 homelab-backup-pull.sh "$bin"

# macOS lets a background job use an external disk only with the person's permission, and it asks
# for apps, not for /bin/bash. So the job runs inside a tiny app of its own: the permission covers
# this app and external disks, instead of full disk access for every bash script.
osacompile -o "$app" -e "try
	do shell script \"VOLUME_UUID=$uuid /bin/bash '$bin' >> '$log' 2>&1\"
end try"
info=$app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string "$label" "$info"
plutil -replace LSUIElement -bool true "$info" # no Dock icon
plutil -replace NSRemovableVolumesUsageDescription -string "Guardar a cópia dos backups do arroz neste disco." "$info"
codesign --force --sign - "$app"

cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>Label</key><string>$label</string>
	<key>ProgramArguments</key><array><string>$app/Contents/MacOS/applet</string></array>
	<key>StartOnMount</key><true/>
	<key>StartInterval</key><integer>3600</integer>
	<key>RunAtLoad</key><true/>
	<key>ProcessType</key><string>Background</string>
</dict></plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Instalado. Se o macOS pedir acesso ao disco externo, carrega em Permitir. Log: $log"
