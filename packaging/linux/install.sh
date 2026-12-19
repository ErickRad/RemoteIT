#!/bin/sh
# Installs RemoteIT Receiver on any distribution. Run from the unpacked archive:
#   sudo ./install.sh            install or update
#   sudo ./install.sh --remove   uninstall (settings in ~/.config/remoteit stay)
set -eu
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Run it with sudo." >&2; exit 1; }

app=/opt/remoteit-receiver
rule=/etc/udev/rules.d/60-remoteit.rules
module=/etc/modules-load.d/remoteit.conf
desktop=/usr/share/applications/io.github.erickrad.remoteit.receiver.desktop
icon=/usr/share/icons/hicolor/256x256/apps/remoteit-receiver.png

if [ "${1:-}" = --remove ]; then
    rm -rf "$app"
    rm -f "$rule" "$module" "$desktop" "$icon"
    udevadm control --reload || true
    echo "RemoteIT Receiver removed."
    exit 0
fi

[ -x receiver/remoteit-receiver ] || { echo "receiver/ not found next to this script." >&2; exit 1; }
rm -rf "$app"
cp -r receiver "$app"
chmod -R u=rwX,go=rX "$app"
install -Dm644 60-remoteit.rules "$rule"
install -Dm644 io.github.erickrad.remoteit.receiver.desktop "$desktop"
install -Dm644 icon.png "$icon"
mkdir -p "$(dirname "$module")"
echo uinput > "$module"
modprobe uinput || true
udevadm control --reload && udevadm trigger --name-match=uinput || true
echo "Installed. Open RemoteIT Receiver from the menu."
