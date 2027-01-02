package main

import (
	"net"
	"net/netip"
	"strings"
)

// normalizeSystemDnsServers cleans physical DNS addresses received from
// HarmonyOS NetManager before handing them to Mihomo's systemResolver.
// Mihomo's dns.newClient splits addresses with net.SplitHostPort, so bare
// IPv4/IPv6 addresses (e.g. "223.5.5.5", "2400:3200::1") must be normalized
// to host:port form ("223.5.5.5:53", "[2400:3200::1]:53"). Any loopback or
// local TUN IPv4/IPv6 address is stripped to prevent DNS self-loops.
func normalizeSystemDnsServers(dnsList string) []string {
	rawParts := strings.Split(dnsList, ",")
	cleaned := make([]string, 0, len(rawParts))
	seen := make(map[string]struct{}, len(rawParts))
	for _, item := range rawParts {
		addr := strings.TrimSpace(item)
		if addr == "" {
			continue
		}
		host := strings.ToLower(addr)
		if parsed, err := netip.ParseAddr(addr); err == nil {
			unmapped := parsed.Unmap()
			host = strings.ToLower(unmapped.String())
			addr = net.JoinHostPort(unmapped.String(), "53")
		} else if h, p, err := net.SplitHostPort(addr); err == nil && h != "" && p != "" {
			if parsed, perr := netip.ParseAddr(h); perr == nil {
				unmapped := parsed.Unmap()
				host = strings.ToLower(unmapped.String())
				addr = net.JoinHostPort(unmapped.String(), p)
			} else {
				host = strings.ToLower(h)
			}
		}
		if strings.HasPrefix(host, "172.19.0.") ||
			strings.HasPrefix(host, "127.") ||
			strings.HasPrefix(host, "fdfe:dcba:9876:") ||
			host == "::1" || host == "localhost" || host == "0.0.0.0" || host == "::" {
			continue
		}
		key := strings.ToLower(addr)
		if _, exists := seen[key]; exists {
			continue
		}
		seen[key] = struct{}{}
		cleaned = append(cleaned, addr)
	}
	return cleaned
}
