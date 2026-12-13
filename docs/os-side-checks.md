# Checks that stay in the OS repository

These test cases came from the Novrin OS repository's `tools/tests/` with the rest of the suites.
They check how the OS image installs and places Novrin VPN, not the app itself, so they were
removed from this repository's copies when it was extracted. The OS repository keeps them (Plan 4
points them at the installed RPM instead of `desktop/shell/runtime/`).

## From `tools/tests/test-novrin-vpn.sh`

- `build.sh installs the command, helper, dispatcher, polkit files and unit, and checks nft`

## From `tools/tests/test-vpn-plasmoid.sh`

- `kit: identical to org.novrin.shield's, and FullView imports it` (the comparison with Shield's
  kit; the import check stays here as `kit: FullView imports it`)
- `build.sh: asserts the VPN app's kit is installed`
- `tray: shown on new desktops and added for existing users` (`layouts/signature.js`,
  `layouts/classic.js`, `plasma-updates/aevora-2026-12-vpn.js`)
- `build.sh: install_plasmoid org.novrin.vpn`
- `build.sh: in the installed-tree comparison loop`
- `build.sh: installs org.novrin.vpn.desktop`
- `build.sh: asserts the metadata id, the notification area key, the tray update and the desktop entry`
- `R21: KWin gives the plasmawindowed window titled with the plasmoid's name the org.novrin.vpn entry (dock icon and name)`
- `R21: build.sh installs the window rules as /etc/xdg/kwinrulesrc and checks them`
