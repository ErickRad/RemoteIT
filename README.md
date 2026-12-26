<img src="packaging/icon.svg" width="72" alt="">

# RemoteIT

Use your phone as the mouse and keyboard of your computer, over the local network or Bluetooth.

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

## Contents

1. [Install the receiver on the computer](#1-install-the-receiver-on-the-computer)
2. [Install the app on the phone](#2-install-the-app-on-the-phone)
3. [Pair the phone](#3-pair-the-phone)
4. [Use it](#4-use-it)
5. [Bluetooth mode](#5-bluetooth-mode)
6. [Wake the computer from the phone](#6-wake-the-computer-from-the-phone)
7. [Problems](#7-problems)
8. [Build it yourself](#8-build-it-yourself)

Download what you need from [Releases](https://github.com/ErickRad/RemoteIT/releases/latest), under **Assets**:

| File | For |
|---|---|
| `RemoteIT.apk` | Android phones |
| `RemoteIT-Receiver-windows-x64.zip` | Windows 10 and 11 |
| `remoteit-receiver_2.0.1_amd64.deb` | Debian, Ubuntu, Mint, KDE neon, Pop!_OS |
| `remoteit-receiver-2.0.1-linux-x64.tar.gz` | Any other 64-bit Linux |

## 1. Install the receiver on the computer

The receiver is the small app on the computer that the phone talks to.

### Debian, Ubuntu, Mint, KDE neon

1. Download `remoteit-receiver_2.0.1_amd64.deb` from [Releases](https://github.com/ErickRad/RemoteIT/releases/latest).
2. Open a terminal in the folder where it was saved and run:

   ```sh
   sudo apt install ./remoteit-receiver_2.0.1_amd64.deb
   ```

3. Open **RemoteIT Receiver** from the applications menu.

To uninstall: `sudo apt remove remoteit-receiver`.

### Other Linux distributions

1. Download `remoteit-receiver-2.0.1-linux-x64.tar.gz` from [Releases](https://github.com/ErickRad/RemoteIT/releases/latest).
2. Unpack and install it:

   ```sh
   tar xf remoteit-receiver-2.0.1-linux-x64.tar.gz
   cd remoteit-receiver-2.0.1-linux-x64
   sudo ./install.sh
   ```

3. Open **RemoteIT Receiver** from the applications menu.

To uninstall: `sudo ./install.sh --remove` from the same folder.

The receiver needs GTK 3, which every desktop Linux already has.

### Windows

1. Download `RemoteIT-Receiver-windows-x64.zip` from [Releases](https://github.com/ErickRad/RemoteIT/releases/latest).
2. Right-click the file, choose **Extract All**, and pick a folder that stays, such as
   `Documents\RemoteIT`. Do not run it from inside the zip.
3. Open the folder and run `RemoteIT-Receiver.exe`.
4. Windows may say "Windows protected your PC", because the app is not signed. Click
   **More info**, then **Run anyway**. It only asks once.
5. When Windows asks about the firewall, allow it on **private networks**.
6. To find it again, right-click `RemoteIT-Receiver.exe` and choose **Pin to Start**, or turn on
   **Open when I log in** (below).

Keep the whole folder together: the `.exe` needs the files next to it.

### Closing the window

Closing the window does not stop the receiver: the phone keeps working over Wi-Fi. Open
**RemoteIT Receiver** again from the menu to bring the window back. It also comes back by itself
when a phone asks to pair. To stop it, click **Quit RemoteIT Receiver** under **This computer**.

### Open it when you log in

In the receiver, under **This computer**, turn on **Open when I log in**. Then the phone can
connect without you touching the computer.

## 2. Install the app on the phone

1. On the phone, open [Releases](https://github.com/ErickRad/RemoteIT/releases/latest) and download `RemoteIT.apk`.
2. Open the file. If Android asks, allow your browser or file manager to install unknown apps.
3. Tap **Install**.

If you had RemoteIT version 1, uninstall it first: version 2 is a new app.

From a computer with [adb](https://developer.android.com/tools/adb) you can also run
`adb install RemoteIT.apk`.

## 3. Pair the phone

The phone and the computer must be on the same Wi-Fi or network.

1. Open RemoteIT Receiver on the computer and click **Pair a phone**. A QR code appears.
2. Open RemoteIT on the phone and tap **Scan QR Code**.
3. Point the camera at the QR code on the computer's screen.

No camera? Under **Nearby** on the phone, tap the computer's name. Both screens show 6 digits: if
they are the same, click **Digits match** on the computer.

The network blocks discovery and the computer never shows under **Nearby**? Tap
**Add by address** and type the computer's IP address. On Linux, `hostname -I` shows it; on
Windows, `ipconfig`.

Next time, tap the computer's name in the list. With **Settings > Open the last computer** on,
the app opens it by itself as soon as it finds it.

To remove a phone, click the remove button next to it under **Paired phones** in the receiver.
To remove a computer from the phone, tap the remove button next to it in the list.

## 4. Use it

Once connected, the app has four tabs at the bottom.

### Touchpad

| Gesture | What it does |
|---|---|
| Tap | Left click |
| Tap, then touch again and move | Drag |
| Two-finger tap, or hold one finger still | Right click |
| Three-finger tap | Middle click |
| Two fingers up or down | Scroll |
| Two fingers apart or together | Zoom |
| Three fingers left or right | Switch to the next or previous window |
| Three fingers up | Show all windows |
| Three fingers down | Show the desktop |
| One finger on the right edge | Scroll strip (turn it on in **Settings**) |

The three buttons under the pad are left, middle and right click.

**Air mouse**: tap the **Air mouse** button to point by moving the phone, or hold it to use the
air mouse only while you hold it. While it is on:

- **Volume down** is the left click and **volume up** the right click. Hold one to drag.
- Hold the **middle** button and tilt the phone to scroll. A short tap is still a middle click.
- A finger on the pad holds the pointer still.

Left-handed? Turn on **Settings > Swap left and right**. It swaps the buttons and the volume keys.

### Keyboard

- Tap the text field and type with the phone's keyboard. The text goes to the computer as you
  type.
- **Type what is copied on this phone** types the phone's clipboard on the computer. It works in
  fields that block pasting and over Bluetooth.
- The keys give Esc, Tab, Del, arrows, Home, End, PgUp, PgDn and F1 to F12. Ctrl, Alt, Shift and
  the system key stay down for the next key, so Ctrl then C copies.
- **Numbers** is a number pad.
- **Shortcuts**: common shortcuts such as copy and paste. Tap **New** to make your own; hold one
  you made to delete it.
- **Saved texts**: tap **New** to save a text you type often, such as an e-mail address. Tap it to
  type it on the computer; hold it to delete it.

### Media

- See what is playing on the computer. Play, pause, previous and next track, and volume.
- Drag or tap the progress bar to jump to a point. The buttons beside the times go back or ahead
  10 seconds. Seeking works on Linux, with players that support it (most do).
- **Slides**: next and previous slide for presentations. The first press starts a clock that
  vibrates every 5 minutes, so you know the time without looking. **Reset** sets it back to
  zero.

### Computer

- **Send files**: pick photos or documents. They are saved in the computer's Downloads folder.
  You can also share from any app: tap **Share**, pick **RemoteIT**, then the computer. A file with
  the same name is never replaced: the new one gets a number, like `photo (1).jpg`.
- **Open a link**: type or paste an address to open it in the computer's browser. The last 5
  stay in the list; tap one to open it again.
- **Clipboard**: send the phone's copied text to the computer, or bring the computer's to the
  phone.
- **Battery**: shows the computer's battery, in red when it is low.
- **Keep awake**: the computer's screen does not turn off and it does not sleep while this is on.
  Anyone at the computer can turn it off in the receiver.
- **Sleep timer**: sleep or shut down in 15 minutes to 2 hours. The receiver shows when, with a
  **Cancel** button for whoever is at the computer.
- **Windows**: show all windows, show the desktop, switch, close, back, forward, reload, full
  screen, and screen brightness.
- **Power**: **Lock**, **Sleep**, **Restart** and **Shut down** right away.

### Settings

Tap the gear at the top. You can change the pointer, scroll and air mouse speed, acceleration,
inertia, natural scrolling, the scroll strip, tap and drag, hold for right click, the volume
buttons, swapping left and right, vibration, scroll ticks and opening the last computer. **Lock
RemoteIT** asks for your fingerprint, face or screen lock every time the app opens.

## 5. Bluetooth mode

The phone acts as a Bluetooth mouse and keyboard. The computer needs no app, so this also works
with computers where you cannot install anything. Media, files and power
need the receiver and the network.

The first time:

1. In the app, on the list of computers, tap **Use as a Bluetooth mouse**.
2. Allow the Bluetooth permission if Android asks.
3. Tap **Make this phone visible**.
4. On the computer, add a Bluetooth device and pick your phone. Accept the code on both.
5. Under **Keyboard > Layout of the computer**, choose the computer's keyboard layout so typed
   text comes out right.

Next time, tap the computer under **Paired computers**.

Bluetooth has more delay than Wi-Fi on some computers, mostly when Bluetooth headphones are
playing at the same time. If the pointer lags, use Wi-Fi.

## 6. Wake the computer from the phone

When a paired computer is off or asleep, a power button appears next to it in the list. Tapping
it sends a Wake-on-LAN packet. It only works if the computer allows it:

1. Pair and connect once while the computer is on: the phone learns its network addresses then.
2. In the computer's BIOS or UEFI, turn on **Wake on LAN** (sometimes called "Power on by PCI-E").
3. On Linux, turn it on for the network card, replacing `enp3s0` with yours from `ip link`:

   ```sh
   sudo ethtool -s enp3s0 wol g
   ```

   To keep it after restarts with NetworkManager:
   `nmcli connection modify "<connection name>" 802-3-ethernet.wake-on-lan magic`.
4. On Windows, in **Device Manager > Network adapters > your card > Power Management**, check
   **Allow this device to wake the computer**.

Wake-on-LAN usually works over a network cable only, not Wi-Fi, and only on the same network.

## 7. Problems

**The phone does not find the computer.** Both must be on the same network. Guest networks often
isolate devices. If the network only blocks discovery, use **Add by address**. The firewall must
accept UDP port 47800: `sudo ufw allow 47800/udp` or
`sudo firewall-cmd --add-port=47800/udp --permanent && sudo firewall-cmd --reload`.

**"RemoteIT cannot move the mouse yet" on Linux.** Linux only lets programs create a virtual mouse
(`/dev/uinput`) when a rule allows it. The packages install the rule. Otherwise, click **Copy command**, run it in a terminal, then **Check again**.

**Wrong characters on Linux.** Choose your keyboard layout in the receiver under **Keyboard**: US,
US International or ABNT2. Characters the layout does not have, such as emoji, are skipped.

**Windows ignores the phone in some windows.** Windows blocks input to programs running as
administrator. Run the receiver as administrator to control them.

**"Update RemoteIT Receiver".** The phone has features the receiver does not know yet. Install the
receiver from the same version as the app.

**A file did not arrive.** The app shows "Could not read" when the app that shared it did not let
RemoteIT read it: save it to the phone first and send it with **Send files**. Files are limited to
2 GB each.

## 8. Build it yourself

Needs [Flutter](https://docs.flutter.dev/get-started/install) 3.41 or newer.

| Folder | What it is |
|---|---|
| [`src/App`](src/App) | Phone app |
| [`src/Receiver`](src/Receiver) | Computer app |
| [`src/Shared`](src/Shared) | Protocol and design system used by both |
| [`packaging`](packaging) | Icon and Linux packages |
| [`dist`](dist) | Built files, the same as in Releases |

### Run the tests

```sh
cd src/Shared   && flutter test
cd src/Receiver && flutter test
cd src/App      && flutter test
```

### Run while developing

```sh
cd src/Receiver && flutter run -d linux     # or -d windows
cd src/App      && flutter run              # with the phone connected over adb
```

### Build the receiver for Linux

On Debian or Ubuntu, install the build tools once:

```sh
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev dpkg-dev
```

Then, from the repository folder:

```sh
(cd src/Receiver && flutter build linux --release)
sh packaging/linux/package.sh
```

This writes the `.tar.gz` and the `.deb` to `dist`.

### Build the receiver for Windows

On a Windows computer with Visual Studio and its "Desktop development with C++" workload:

```sh
cd src\Receiver
flutter build windows --release
```

The app is the whole folder `src\Receiver\build\windows\x64\runner\Release`. Zip that folder to
give it to others.

### Build the phone app

```sh
cd src/App
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk ../../dist/RemoteIT-2.0.0.apk
```

Without a signing key the APK is signed with your machine's debug key. That is fine for your own
phones, but a phone can only update the app with an APK signed by the same key.

### Releasing

Publishing needs your own signing key. Create it once and keep a backup: without it, nobody can
update the app.

```sh
keytool -genkey -v -keystore remoteit.jks -keyalg RSA -keysize 4096 -validity 10000 -alias remoteit
```

To sign on your machine, create `src/App/android/key.properties` (git ignores it) with
`storeFile`, `storePassword`, `keyAlias` and `keyPassword`.

To publish a release on GitHub, push a tag such as `v2.0.0`:

```sh
git tag v2.0.0 && git push origin v2.0.0
```

The workflow tests everything, builds the Windows and Linux receivers and the APK, and publishes
them under Releases. Until the repository has the secrets `ANDROID_KEYSTORE` (the file in base64,
from `base64 -w0 remoteit.jks`) and `ANDROID_KEYSTORE_PASSWORD`, the release carries the APK from
`dist`, so build it and commit it first.

## License

[BSD 3-Clause](LICENSE)
