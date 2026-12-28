package managedproxy

import (
	"context"
	"errors"
	"net/netip"
	"strings"
)

var ErrPublicNodeAddress = errors.New("请填写远端服务器的公网 IPv4 地址或域名")

// PublicNodeAddress pins a single target for a host-side setup probe. Use the
// node's numeric bootstrap DoH endpoints, never the system resolver. Check the
// resolved address as well as the original name, including local interfaces.
func PublicNodeAddress(ctx context.Context, server string, bootstrap []string) (netip.Addr, error) {
	local := newLocalServers()
	if local.contains(server) {
		return netip.Addr{}, ErrPublicNodeAddress
	}
	ip, err := netip.ParseAddr(server)
	if err != nil {
		host := normalizeLookupHostname(server)
		if !exactDNSHost(host) || !strings.Contains(host, ".") || strings.HasSuffix(host, ".local") || strings.Trim(host, "0123456789.") == "" {
			return netip.Addr{}, ErrPublicNodeAddress
		}
		ip, err = resolveInfrastructureWith(ctx, host, dohHTTPClient(), bootstrap)
		if err != nil {
			return netip.Addr{}, err
		}
	}
	if !publicIP(ip) || ip.As4()[0] == 0 || ip.As4()[0] >= 240 || local.contains(ip.String()) {
		return netip.Addr{}, ErrPublicNodeAddress
	}
	return ip, nil
}
