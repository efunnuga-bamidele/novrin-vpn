# Version comes from the VERSION file: scripts/build-rpm.sh passes --define "pkg_version X.Y.Z" and
# makes Source0 with git archive.
%{!?pkg_version:%{error:build with scripts/build-rpm.sh, which passes --define "pkg_version X.Y.Z"}}
%global plasmoiddir %{_datadir}/plasma/plasmoids/org.novrin.vpn

Name:           novrin-vpn
Version:        %{pkg_version}
Release:        1
Summary:        Connect to your own Novrin VPN server, with a kill switch
License:        MIT
URL:            https://github.com/efunnuga-bamidele/novrin-vpn
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch

BuildRequires:  systemd-rpm-macros
%{?systemd_requires}
# What the command, the root helper, the dispatcher, the boot unit and the widget run.
Requires:       bash
Requires:       coreutils
Requires:       findutils
Requires:       gawk
Requires:       glibc-common
Requires:       grep
Requires:       NetworkManager
Requires:       nftables
Requires:       plasma-workspace
Requires:       plasma5support
Requires:       polkit
Requires:       python3
Requires:       qrencode
Requires:       sed
Requires:       systemd
Requires:       util-linux-core

%description
One app for your own Novrin VPN server: a Plasma system tray widget that
also opens as a window from the Start menu, and the novrin-vpn command it
runs. Import the setup file your server made (WireGuard, reachable through
a DuckDNS name and a router port forward) and connect. On the server PC
itself the app shows "This PC is your VPN server" and can add a device with
a QR code. A kill switch (firewall rules loaded by a root helper behind
polkit) is put back at boot, and a NetworkManager dispatcher connects your
profile when an open Wi-Fi network comes up.

%prep
%setup -q

%build
# Nothing to build: shell scripts, QML and data files.

%install
install -D -m 0755 linux/bin/novrin-vpn %{buildroot}%{_bindir}/novrin-vpn
install -D -m 0755 linux/libexec/novrin-vpn-killswitch %{buildroot}%{_libexecdir}/novrin-vpn-killswitch
install -D -m 0755 linux/networkmanager/61-novrin-vpn-untrusted %{buildroot}%{_prefix}/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted
install -D -m 0644 linux/polkit/org.novrin.vpn.policy %{buildroot}%{_datadir}/polkit-1/actions/org.novrin.vpn.policy
install -D -m 0644 linux/polkit/49-novrin-vpn.rules %{buildroot}%{_datadir}/polkit-1/rules.d/49-novrin-vpn.rules
install -D -m 0644 linux/systemd/novrin-vpn-killswitch.service %{buildroot}%{_unitdir}/novrin-vpn-killswitch.service
install -D -m 0644 packaging/80-novrin-vpn.preset %{buildroot}%{_presetdir}/80-novrin-vpn.preset
install -D -m 0644 linux/applications/org.novrin.vpn.desktop %{buildroot}%{_datadir}/applications/org.novrin.vpn.desktop
install -D -m 0644 linux/icons/hicolor/scalable/apps/org.novrin.vpn.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/org.novrin.vpn.svg
install -D -m 0644 linux/icons/hicolor/256x256/apps/org.novrin.vpn.png %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/org.novrin.vpn.png
# Every file of the widget's tree, as the OS image's install_plasmoid does. A new file not listed
# in %%files stops the build (installed but unpackaged).
find linux/plasmoid/org.novrin.vpn -type f -print0 | while IFS= read -r -d '' src; do
    install -D -m 0644 "${src}" "%{buildroot}%{plasmoiddir}/${src#linux/plasmoid/org.novrin.vpn/}"
done

%post
%systemd_post novrin-vpn-killswitch.service
# Upgrading from 1.x: drop the old provider= and target= lines, keep the rest of the file.
if [ -f /etc/novrin/vpn/autoconnect ]; then
    sed -i -E '/^[[:space:]]*(provider|target)=/d' /etc/novrin/vpn/autoconnect || :
fi

%preun
%systemd_preun novrin-vpn-killswitch.service

%postun
# No restart on upgrade: the unit is a boot-time oneshot.
%systemd_postun novrin-vpn-killswitch.service

%files
%license LICENSE
%doc README.md CHANGELOG.md
%{_bindir}/novrin-vpn
%{_libexecdir}/novrin-vpn-killswitch
%{_prefix}/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted
%{_datadir}/polkit-1/actions/org.novrin.vpn.policy
%{_datadir}/polkit-1/rules.d/49-novrin-vpn.rules
%{_unitdir}/novrin-vpn-killswitch.service
%{_presetdir}/80-novrin-vpn.preset
%{_datadir}/applications/org.novrin.vpn.desktop
%{_datadir}/icons/hicolor/scalable/apps/org.novrin.vpn.svg
%{_datadir}/icons/hicolor/256x256/apps/org.novrin.vpn.png
%dir %{plasmoiddir}
%dir %{plasmoiddir}/contents
%dir %{plasmoiddir}/contents/config
%dir %{plasmoiddir}/contents/images
%dir %{plasmoiddir}/contents/ui
%dir %{plasmoiddir}/contents/ui/kit
%{plasmoiddir}/contents/config/main.xml
%{plasmoiddir}/contents/images/emblem-key.svg
%{plasmoiddir}/contents/images/emblem-kill-switch.svg
%{plasmoiddir}/contents/images/emblem-location.svg
%{plasmoiddir}/contents/images/emblem-power.svg
%{plasmoiddir}/contents/images/emblem-refresh.svg
%{plasmoiddir}/contents/images/globe-connected.svg
%{plasmoiddir}/contents/images/globe-off.svg
%{plasmoiddir}/contents/images/globe.svg
%{plasmoiddir}/contents/ui/FullView.qml
%{plasmoiddir}/contents/ui/kit/Fill.qml
%{plasmoiddir}/contents/ui/kit/GlobeEmblem.qml
%{plasmoiddir}/contents/ui/kit/GlassTile.qml
%{plasmoiddir}/contents/ui/kit/HeroCard.qml
%{plasmoiddir}/contents/ui/kit/NovrinBackdrop.qml
%{plasmoiddir}/contents/ui/kit/NovrinSwitch.qml
%{plasmoiddir}/contents/ui/kit/RoundAction.qml
%{plasmoiddir}/contents/ui/kit/StatusDot.qml
%{plasmoiddir}/contents/ui/kit/Tokens.qml
%{plasmoiddir}/contents/ui/main.qml
%{plasmoiddir}/metadata.json

%changelog
* Tue Dec 22 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 2.2.0-1
- No Linux change; the Mac app is rebuilt in native Swift

* Mon Dec 21 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 2.1.0-1
- Novrin VPN for Mac (Apple Silicon), with the kill switch

* Wed Dec 16 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 2.0.1-1
- Add a device: plain words when the device file cannot be saved in your home folder

* Wed Dec 16 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 2.0.0-1
- Connects to your own Novrin VPN server: import the .conf it made, or add a device with a QR code on the server PC
- Reconnect to my last profile, kill switch and open Wi-Fi connect are kept
- Upgrading from 1.x removes the old provider data; the kill switch and open Wi-Fi settings stay

* Mon Dec 14 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 1.3.0-1
- New look for the widget: glass tiles, a status card with a globe, a round Connect button
- Keyboard reach, a Refresh button, Locations marks the server in use, amber tray icon when blocked

* Mon Dec 14 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 1.2.0-1
- No Linux change; the version follows the Android app

* Sun Dec 13 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 1.1.0-1
- Quick Connect reconnects the last country used (reconnect-last on|off, connect last)

* Sun Dec 13 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 1.0.1-1
- App icon: the Novrin VPN shield, used by the Start menu entry and the dock

* Sun Dec 13 2026 Bamidele Efunnuga <bamideleefunnuga9@gmail.com> - 1.0.0-1
- First package: the files the Novrin OS image installs, at the same paths
