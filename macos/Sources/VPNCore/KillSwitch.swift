/// The kill switch's rules for pf, macOS's firewall. The helper loads them into its own anchor under com.apple/, so
/// /etc/pf.conf is never edited. Loopback, DHCP and the local network pass, but no DNS outside the tunnel: a question
/// to the router would say where you go. At the "session" line the helper adds the server and the tunnel while connected.
public enum KillSwitch {
    static let sessionMark = "# session rules (the tunnel), added by the helper"
    private static let local4 = "10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255/32"
    private static let local6 = "fe80::/10, fc00::/7, ff00::/8"

    public static let rules = """
        # Novrin VPN kill switch, written by Novrin VPN. Removed when the kill switch is turned off.
        pass quick on lo0 all
        pass out quick inet proto udp from any port 68 to any port 67
        pass in quick inet proto udp from any port 67 to any port 68
        pass out quick inet6 proto udp from any port 546 to any port 547
        pass in quick inet6 proto udp from any port 547 to any port 546
        \(sessionMark)
        block drop out quick proto { udp tcp } from any to any port 53
        pass out quick inet from any to { \(local4) }
        pass in quick inet from { \(local4) } to any
        pass out quick inet6 from any to { \(local6) }
        pass in quick inet6 from { \(local6) } to any
        block drop out quick all
        block drop in quick all

        """
}
