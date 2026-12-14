# Novrin VPN

One app for NordVPN and Surfshark on Novrin. It lives in the system tray as a Plasma widget and
opens as a window from the Start menu.

- **NordVPN**: connect to the fastest server or a chosen country, through NordVPN's own app
  (installed by Novrin; not a dependency of this package).
- **Surfshark**: Surfshark has no command line on Linux, so import one WireGuard `.conf` file from
  your Surfshark account (Manual setup, WireGuard). Its key reaches every Surfshark location, which
  come from Surfshark's public server list. The private key is never printed.
- **One VPN at a time**: connecting one disconnects the other first.
- **Kill switch**: blocks the internet if the VPN drops. For NordVPN it uses NordVPN's own; for
  Surfshark an nftables table loaded by a small root helper behind polkit, put back at boot before
  the network starts.
- **Open Wi-Fi**: optionally connects the last VPN you used when an open Wi-Fi network comes up,
  waiting until a hotel or café sign-in page is done (when the kill switch is off).
- **Reconnect to my last country** (Settings, on by default): Connect goes back to the country or
  location you used last ("Connect to United Kingdom"); with the setting off, nothing recorded, or
  a place picked in Locations, it connects as before. When NordVPN's own auto-connect is already
  on, it follows the last NordVPN country; Novrin never turns it on.

## Installing

Included in Novrin; updates arrive with system updates.

## Android

Novrin VPN for Android (`org.novrin.vpn`, Android 10 and later; phone and tablet use the same APK).
Install it from the Novrin Store, or download `novrin-vpn-X.Y.Z.apk` from the
[latest release](https://github.com/efunnuga-bamidele/novrin-vpn/releases/latest) and open it on
the phone (Android asks you to allow installs from the app you opened it with).

- **Surfshark** is a real VPN on the phone. Import one WireGuard `.conf` file from your Surfshark
  account (Manual setup, WireGuard). The private key is encrypted on the phone and left out of
  backups. Every location from Surfshark's public server list can be picked, with search;
  Connect and Disconnect; "Reconnect to my last country"; a Quick Settings tile. It also connects
  when Android starts it as the always-on VPN. IPv6 is routed into the tunnel, so it cannot
  bypass it.
- **Kill switch**: Android's own Always-on VPN with "Block connections without VPN". The app opens
  that settings page; it cannot switch it on itself.
- **NordVPN** has no public interface for other apps, so the app only has an "Open NordVPN" button.

Limits: one VPN at a time (Android allows one), Surfshark only through an imported `.conf`, and
Android 10 or later.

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

- `novrin-vpn connect last`: the last provider and place (Quick Connect); NordVPN's fastest server
  when nothing is recorded or the setting is off.
- `novrin-vpn reconnect-last on|off`: the "Reconnect to my last country" setting
  (`reconnect_last` in `~/.config/novrin/vpn.conf`); `status` prints it as `reconnect_last=` with
  the last place as `last_label=`.

## Tests

```
bash tests/test-novrin-vpn.sh
bash tests/test-vpn-plasmoid.sh
shellcheck linux/bin/* linux/libexec/* linux/networkmanager/* tests/*.sh scripts/*.sh
```

The tests use stand-ins for `nordvpn`, `nmcli`, `pkexec`, `nft` and the rest in a temporary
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
