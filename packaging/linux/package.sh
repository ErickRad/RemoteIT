#!/bin/sh
# Builds dist/remoteit-receiver-<version>-linux-x64.tar.gz and the .deb.
# Needs: flutter build linux --release (in src/Receiver), dpkg-deb.
set -eu
cd "$(dirname "$0")/../.."
version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' src/Receiver/pubspec.yaml)
bundle=src/Receiver/build/linux/x64/release/bundle
[ -x "$bundle/remoteit-receiver" ] || { echo "Build the receiver first." >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist

# Any distribution.
name=remoteit-receiver-$version-linux-x64
mkdir "$work/$name"
cp -r "$bundle" "$work/$name/receiver"
cp packaging/linux/install.sh packaging/linux/60-remoteit.rules packaging/linux/*.desktop packaging/icon.png LICENSE "$work/$name/"
chmod 755 "$work/$name/install.sh"
tar -C "$work" --owner=0 --group=0 -czf "dist/$name.tar.gz" "$name"

# Debian, Ubuntu, Mint, KDE neon...
deb=$work/deb
mkdir -p "$deb/DEBIAN" "$deb/opt"
cp -r "$bundle" "$deb/opt/remoteit-receiver"
install -Dm644 packaging/linux/60-remoteit.rules "$deb/usr/lib/udev/rules.d/60-remoteit.rules"
install -Dm644 packaging/linux/io.github.erickrad.remoteit.receiver.desktop -t "$deb/usr/share/applications"
install -Dm644 packaging/icon.png "$deb/usr/share/icons/hicolor/256x256/apps/remoteit-receiver.png"
install -Dm644 LICENSE "$deb/usr/share/doc/remoteit-receiver/copyright"
mkdir -p "$deb/usr/lib/modules-load.d"
echo uinput > "$deb/usr/lib/modules-load.d/remoteit.conf"
chmod -R u=rwX,go=rX "$deb"
cat > "$deb/DEBIAN/control" <<EOF
Package: remoteit-receiver
Version: $version
Architecture: amd64
Maintainer: RemoteIT <https://github.com/ErickRad/RemoteIT>
Installed-Size: $(du -sk "$deb" | cut -f1)
Depends: libgtk-3-0t64 | libgtk-3-0, libstdc++6, udev
Section: utils
Priority: optional
Homepage: https://github.com/ErickRad/RemoteIT
Description: Control this computer from your phone
 RemoteIT Receiver lets phones you pair use this computer's mouse and
 keyboard over the local network, encrypted. Works on Wayland and X11.
EOF
cat > "$deb/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = configure ]; then
    modprobe uinput || true
    udevadm control --reload && udevadm trigger --name-match=uinput || true
fi
EOF
chmod 755 "$deb/DEBIAN/postinst"
dpkg-deb --root-owner-group --build "$deb" "dist/remoteit-receiver_${version}_amd64.deb" >/dev/null
ls -lh dist
