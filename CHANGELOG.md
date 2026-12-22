# Changelog

## 2.2.0

- **Mac**: the app is now native (Swift) instead of Electron: a much smaller download, less memory,
  and the globe rests while nobody can see it. The animations, words and settings stay the same.
  - It needs macOS 14 or later.
  - Your profiles, settings and a connected tunnel carry over. The first time you connect, macOS asks for your
    Mac password once, so the app can read the earlier version's key: choose Always Allow.
  - Quitting while a change is under way finishes the change first.
  - The files that run with administrator rights are checked against fingerprints inside the app before they run, so
    changing those files alone no longer gets them run.
  - A profile whose name differs only in capitals from a saved one is refused instead of replacing it.

## 2.1.0

- **New**: Novrin VPN for Mac (Apple Silicon), from the Novrin Store or the release's `.dmg`.
  - Lives in the menu bar and opens as a window. Import your server's `.conf` (file picker or
    drag it onto the window); the profile is encrypted with a key in your Keychain and the
    private key is never shown.
  - Connect, Disconnect and "Reconnect to my last profile". The WireGuard tools are bundled; connecting
    and kill-switch changes ask for your administrator password.
  - **Kill switch** with macOS's pf firewall: only the tunnel, your server and the local network
    get through, no DNS leaves the Mac outside the tunnel, and it stays on after a restart until
    you turn it off.
  - Not on Mac: "Add a device" (acting as the server) and connecting on open Wi-Fi. After a
    network change, disconnect and connect again. Quitting the app leaves a connected tunnel up.
  - The first open needs Open Anyway in System Settings, Privacy & Security.
- The Mac window moves like the Linux app: turning globe, ripples and a progress ring while it connects.
- The administrator helper runs from a root-owned copy in /Library/Application Support/Novrin VPN, with a clean environment; a kill switch that can't take effect at startup stays set and shows a warning with Try again.

## 2.0.1

- **Add a device** (server PC): when Novrin Server cannot save the device file in your home
  folder, the app now says so in plain words. Nothing is added, and you can try again.

## 2.0.0

- **Gone**: NordVPN and Surfshark. Novrin VPN no longer works with either of them.
- **New**: Novrin VPN connects to your own Novrin VPN server, your home PC running Novrin Server
  (WireGuard, reachable through a DuckDNS name and a router port forward).
  - Import the `.conf` the server made: `novrin-vpn import FILE`. On Android, scan its QR code.
  - On the server PC itself the app shows "This PC is your VPN server" and an "Add a device"
    button that shows a QR code (`novrin-vpn server add-device NAME`).
  - The package now needs `qrencode`.
- **Kept**: the kill switch (put back at boot), connecting on open Wi-Fi after a captive-portal
  wait, reconnect to my last profile, the Quick Settings tile and always-on VPN on Android, and
  IPv6 routed into the tunnel.
- **Upgrading from 1.x**: the old provider data and connections are removed. The kill switch and
  open Wi-Fi settings are kept.
- Coming in the same release: colour styles (Novrin, Violet, Emerald, Ember) and new motion.

## 1.3.0

- **New look**, on the desktop and on Android: a deep navy window with glass tiles, a large status
  card with a globe that turns teal when connected, and a round Connect / Disconnect button with a
  ring while it connects. The same design as Novrin Shield and Novrin Memory Guard.
- **Android**:
  - When Surfshark's server list can't load, the message now says what failed (for example "Couldn't look up api.surfshark.com"), with Retry and a Refresh button.
  - Picking a location selects it, and Connect goes there. While connected, a pick switches to it.
  - Larger text, TalkBack labels, and touch targets of at least 48 dp.
  - The status bar no longer overlaps the app.
  - Tablets show the location list beside the controls.
- **Desktop**:
  - Keyboard reach (Tab, Enter, Escape).
  - A Refresh button.
  - Locations marks the server actually in use.
  - "In use" follows the provider you used last, when it is ready.
  - The tray icon is amber, not red, while the kill switch blocks the internet.
  - Animations pause while the window is minimised.
  - Settings shows only settings that can be changed.

## 1.2.0

- **Novrin VPN for Android** (`org.novrin.vpn`, Android 10 and later). Surfshark as a real VPN on
  the phone: import one WireGuard `.conf` file from your Surfshark account. Its private key is
  encrypted on the phone and left out of backups. Every location from Surfshark's public server
  list is there to pick, with search; Connect and Disconnect; "Reconnect to my last country"; a
  Quick Settings tile; and it connects when Android starts it as the always-on VPN. IPv6 is routed
  into the tunnel too, so it cannot bypass it.
- **Kill switch**: Android's own Always-on VPN with "Block connections without VPN" is the kill
  switch. The app opens that settings page; an app cannot switch it on by itself.
- **NordVPN** on Android: only an "Open NordVPN" button, because NordVPN has no public interface
  for other apps to connect with.
- The signed APK, `novrin-vpn-1.2.0.apk`, is attached to the release next to the RPM.
- Linux: no change; the version follows the Android app.

## 1.1.0

- **Reconnect to my last country.** The widget's main Connect button (and the popup's switch and
  the tray menu's Connect) now goes back to the country or location you used last, and says so:
  "Connect to United Kingdom". With nothing recorded yet, with the setting off, or after you pick
  a place in Locations, it connects as before (NordVPN's fastest server, or the place you chose).
  The button falls back to plain "Connect" when the place's name is too long to fit.
- A new switch in Settings, "Reconnect to my last country", on by default.
- After a NordVPN country connects with the setting on, NordVPN's own auto-connect at start-up is
  moved to that country, but only when that auto-connect is already turned on: Novrin never turns
  it on itself, leaves it alone after a "fastest" connect, and a failure to change it is only a
  warning, never a dropped connection.
- Command line: `novrin-vpn connect last` and `novrin-vpn reconnect-last on|off`; `status` adds
  `reconnect_last=`, `last_provider=` and `last_label=` (the last place, with spaces). A stored place with
  characters Novrin cannot use is refused with a clear message.

## 1.0.1

- App icon: the Novrin VPN shield (`org.novrin.vpn`, SVG and 256 px PNG). The Start menu entry and the
  dock use it instead of the theme's generic `network-vpn` glyph; the tray icon is unchanged.

## 1.0.0

- Extracted from the Novrin OS repository (`efunnuga-bamidele/novrin`) with its git history.
  No behaviour change: the command, kill switch helper, open Wi-Fi dispatcher, polkit files, boot
  unit, tray widget and desktop entry are the files the OS shipped.
- The tray widget's metadata now gives its licence as MIT, like the rest of the repository
  (it said GPL-2.0-or-later).
- The boot unit test now fails when the unit lacks a required line (it passed before).
- Packaged as a noarch RPM (`novrin-vpn-1.0.0-1.noarch.rpm`), built and checked in CI; the kill
  switch unit is enabled by a systemd preset.
