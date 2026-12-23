<img src="packaging/icon.svg" width="72" alt="">

# RemoteIT

Use your phone as the mouse and keyboard of your computer, over the local network.

- **Touchpad**: tap, double tap, tap and drag, two-finger scroll and zoom, three-finger swipes,
  and a light tick per scroll notch.
- **Air mouse**: point with the phone's gyroscope. The volume keys click, and holding the middle
  key scrolls by tilting.
- **Keyboard**: type with the phone's keyboard, plus arrows, function keys, a number pad,
  shortcuts and saved texts. It can type what is copied on the phone, even over Bluetooth.
- **Media and presentations**: what is playing, seeking, volume, tracks, and slides with a clock.
- **Files**: share photos and documents to the Downloads folder of the computer.
- **Power**: lock, sleep, shut down now or with a timer, keep awake, see the battery, and wake the
  computer up from the phone (Wake-on-LAN).
- **Bluetooth**: works as a Bluetooth mouse and keyboard with no app on the computer.
- **Encrypted**: only phones you paired can control the computer. See [PROTOCOL.md](PROTOCOL.md).

| | Supported |
|---|---|
| Phone | Android 7 or newer |
| Computer | Linux (Wayland and X11) and Windows 10 or newer, 64-bit |

iOS and macOS are not supported. The iOS project is in the repository but nobody maintains it.

## Install

Download from [Releases](https://github.com/ErickRad/RemoteIT/releases).

**Phone**: install the `.apk`. Version 2 is a new app, so uninstall version 1.

**Debian, Ubuntu, Mint, KDE neon**

```sh
sudo apt install ./remoteit-receiver_2.0.0_amd64.deb
```

**Other Linux distributions**

```sh
tar xf remoteit-receiver-2.0.0-linux-x64.tar.gz
cd remoteit-receiver-2.0.0-linux-x64
sudo ./install.sh            # sudo ./install.sh --remove to uninstall
```

**Windows**: unzip and run `RemoteIT-Receiver.exe`. Allow it on private networks when Windows asks.

## Use

1. Open RemoteIT Receiver on the computer.
2. In the app, tap **Scan QR Code** and point at the screen.

No camera? Tap the computer under **Nearby** and confirm that both screens show the same 6 digits.
Next time just tap the computer's name.

## Problems

**The phone does not find the computer.** Both must be on the same network. Guest networks often
isolate devices. If the network only blocks discovery, use **Add by address**. The firewall must
accept UDP port 47800: `sudo ufw allow 47800/udp` or
`sudo firewall-cmd --add-port=47800/udp --permanent && sudo firewall-cmd --reload`.

**"RemoteIT cannot move the mouse yet" on Linux.** Linux only lets programs create a virtual mouse
(`/dev/uinput`) when a rule allows it. The packages install the rule; otherwise, copy the command
the receiver shows.

**Wrong characters on Linux.** Choose your keyboard layout in the receiver: US, US International or
ABNT2. Characters the layout does not have, such as emoji, are skipped.

**Windows ignores the phone in some windows.** Windows blocks input to programs running as
administrator. Run the receiver as administrator to control them.

## Develop

Needs Flutter 3.41 or newer.

| Folder | What it is |
|---|---|
| [`src/App`](src/App) | Phone app |
| [`src/Receiver`](src/Receiver) | Computer app |
| [`src/Shared`](src/Shared) | Protocol and design system used by both |
| [`packaging`](packaging) | Icon and Linux packages |

```sh
cd src/Shared   && flutter test
cd src/Receiver && flutter test && flutter run -d linux     # or -d windows
cd src/App      && flutter test && flutter run
```

Linux packages: `flutter build linux --release` in `src/Receiver`, then `packaging/linux/package.sh`.

### Releasing

Publishing needs your own signing key. Create it once and keep a backup: without it, nobody can
update the app.

```sh
keytool -genkey -v -keystore remoteit.jks -keyalg RSA -keysize 4096 -validity 10000 -alias remoteit
```

Add these secrets to the GitHub repository: `ANDROID_KEYSTORE` (the file in base64, from
`base64 -w0 remoteit.jks`) and `ANDROID_KEYSTORE_PASSWORD`. Then push a tag such as `v2.0.0`:
the workflow builds everything and opens a draft release.

To sign on your machine, create `src/App/android/key.properties` (git ignores it) with
`storeFile`, `storePassword`, `keyAlias` and `keyPassword`.

## License

[BSD 3-Clause](LICENSE)
