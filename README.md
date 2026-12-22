# Novrin VPN

Connect to your own Novrin VPN server: your home PC running Novrin Server (WireGuard, reachable
through a DuckDNS name and a router port forward). It lives in the system tray as a Plasma widget
and opens as a window from the Start menu.

- **Import your server's profile**: `novrin-vpn import FILE` takes the `.conf` the server made. The
  private key is never printed.
- **On the server PC**: the app shows "This PC is your VPN server" and an "Add a device" button
  that shows a QR code (`novrin-vpn server add-device NAME`; needs `qrencode`).
- **Kill switch**: blocks the internet if the VPN drops. An nftables table loaded by a small root
  helper behind polkit, put back at boot before the network starts.
- **Open Wi-Fi**: optionally connects your profile when an open Wi-Fi network comes up, waiting
  until a hotel or café sign-in page is done (when the kill switch is off).
- **Reconnect to my last profile** (Settings, on by default): Connect goes back to the profile you
  used last.

## Installing

Included in Novrin; updates arrive with system updates.

## Android

Novrin VPN for Android (`org.novrin.vpn`, Android 10 and later; phone and tablet use the same APK).
Install it from the Novrin Store, or download `novrin-vpn-X.Y.Z.apk` from the
[latest release](https://github.com/efunnuga-bamidele/novrin-vpn/releases/latest) and open it on
the phone (Android asks you to allow installs from the app you opened it with).

- **Your own server**: scan the QR code your server shows (or import its `.conf` file). The
  private key is encrypted on the phone and left out of backups. Connect and Disconnect;
  "Reconnect to my last profile"; a Quick Settings tile. It also connects when Android starts it
  as the always-on VPN. IPv6 is routed into the tunnel, so it cannot bypass it.
- **Kill switch**: Android's own Always-on VPN with "Block connections without VPN". The app opens
  that settings page; it cannot switch it on itself.

Limits: one VPN at a time (Android allows one), only your own server's profiles, and Android 10 or
later.

The Gradle project is in `android/` (JDK 17, Android SDK with platform 35):

```
cd android && ./gradlew testDebugUnitTest lintDebug assembleDebug
```

## Android release signing

A `vX.Y.Z` tag builds the release APK signed with the app's key, which lives only in GitHub Actions
secrets. Create the key once, on your own computer:

```
scripts/make-android-keystore.sh            # writes ~/novrin-vpn-release.jks, alias novrin-vpn
```

It asks for a password without showing it and prints the `gh secret set` commands for the four
secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. Back up the keystore and its password offline: without them no update can
be signed with the same key. A release run without all four secrets fails before building and
names the missing ones. Without the keystore variables a local `assembleRelease` builds an
unsigned `app-release-unsigned.apk`.

## Mac

Novrin VPN for Mac. Install it from the Novrin Store, or download `novrin-vpn-X.Y.Z-arm64.dmg` from
the [latest release](https://github.com/efunnuga-bamidele/novrin-vpn/releases/latest) and drag it
to Applications. It needs macOS 14 or later on an Apple Silicon Mac.

The first time you open it, macOS says it can't check the developer. Open System Settings, then
Privacy & Security, and choose Open Anyway (on older macOS, right-click the app and choose Open).
You only need to do this once.

- **Menu bar and window**: it lives in the menu bar (a globe, filled when connected) and opens as
  a window.
- **Your own server**: import the `.conf` your server made, with the file picker or by dragging it
  onto the window. The profile is encrypted with a key in your Mac's Keychain, and the private
  key is never shown.
- **Connect and Disconnect**; "Reconnect to my last profile". Connecting and changing the kill
  switch ask for your administrator password. The WireGuard tools are bundled, so there is
  nothing else to install.
- **Kill switch**: macOS's built-in pf firewall blocks everything except the tunnel, your server
  and the local network. It stays on after a restart until you turn it off. While it is on, no
  DNS leaves the Mac outside the tunnel (only the app's helper may look up your server's name,
  just before connecting). Hotel and café Wi-Fi sign-in pages won't load while it is on: turn it
  off to sign in, then on again.

Not on Mac: acting as the VPN server ("Add a device"), and connecting on open Wi-Fi (macOS only
shows a Wi-Fi network's security to apps with location access). After a network change,
disconnect and connect again: DNS and the route to your server are not re-applied automatically.
Quitting the app leaves a connected tunnel up, so Disconnect first.
The app runs its helper and WireGuard tools from a root-owned copy in `/Library/Application Support/Novrin VPN/bin`; to uninstall, Disconnect, turn the kill switch off, quit, delete the app, then run `sudo rm -rf "/Library/Application Support/Novrin VPN"`.

The app is written in Swift, in `macos/` (Xcode 26 or later, Homebrew `wireguard-tools`). It uses
[novrin-kit](https://github.com/efunnuga-bamidele/novrin-kit), which must sit next to this repository:

```
git clone https://github.com/efunnuga-bamidele/novrin-kit ../novrin-kit
cd macos
scripts/prepare-mac.sh                # the WireGuard tools and the icon
scripts/test.sh                       # the app
node --test test/*.test.js            # the root helper, with stand-ins for every tool that changes the Mac
scripts/build-app.sh --dmg            # .build/app/novrin-vpn-X.Y.Z-arm64.dmg
```

A release: push the tag, wait until GitHub has made the release, then add the signed `.dmg` from the Mac that holds the
signing identity:

```
NOVRIN_SIGN=IDENTITY macos/scripts/attach-to-release.sh
```

A debug build works only on a made-up home folder (`NOVRIN_VPN_TRIAL_HOME`), so trying one never
touches this Mac's network.

## Layout

| Path | Installed as |
| --- | --- |
| `linux/bin/novrin-vpn` | `/usr/bin/novrin-vpn`, the command the widget runs |
| `linux/libexec/novrin-vpn-killswitch` | `/usr/libexec/novrin-vpn-killswitch`, the root helper (via pkexec) |
| `linux/networkmanager/61-novrin-vpn-untrusted` | `/usr/lib/NetworkManager/dispatcher.d/`, open Wi-Fi auto-connect |
| `linux/polkit/` | `/usr/share/polkit-1/actions/` and `rules.d/` |
| `linux/systemd/novrin-vpn-killswitch.service` | `/usr/lib/systemd/system/`, restores the kill switch at boot |
| `linux/plasmoid/org.novrin.vpn/` | `/usr/share/plasma/plasmoids/org.novrin.vpn/`, the tray widget |
| `linux/applications/org.novrin.vpn.desktop` | `/usr/share/applications/`, the Start menu entry |

Run `novrin-vpn` with no arguments for its commands. Among them:

- `novrin-vpn import FILE`: add the profile your server made.
- `novrin-vpn server add-device NAME`: on the server PC, make a profile for a new device and show
  its QR code.
- `novrin-vpn reconnect-last on|off`: the "Reconnect to my last profile" setting
  (`reconnect_last` in `~/.config/novrin/vpn.conf`); `status` prints it as `reconnect_last=` with
  the last profile as `last_label=`.

## Tests

```
bash tests/test-novrin-vpn.sh
bash tests/test-vpn-plasmoid.sh
shellcheck linux/bin/* linux/libexec/* linux/networkmanager/* tests/*.sh scripts/*.sh
```

The tests use stand-ins for `nmcli`, `pkexec`, `nft` and the rest in a temporary
folder, so they change nothing on the machine. Each prints `ok` or `FAIL` per case and ends with
`N passed, M failed`. They need `bash`, `python3` and `node`; `qmllint` is used when present.

How the Novrin OS image installs and places the app is checked in the OS repository
([docs/os-side-checks.md](docs/os-side-checks.md)).

## Building the RPM

`scripts/build-rpm.sh` builds `dist/novrin-vpn-VERSION-1.noarch.rpm` from the committed tree (needs `rpmbuild`, `systemd-rpm-macros` and `git`).
CI builds it in Fedora 45 and checks it with `scripts/check-rpm.sh` against `packaging/files-expected.txt`; a `vX.Y.Z` tag matching `VERSION` makes a release.

## Design

[docs/design.md](docs/design.md)

## Licence

MIT, see [LICENSE](LICENSE).
