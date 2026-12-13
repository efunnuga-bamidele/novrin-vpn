# Changelog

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
