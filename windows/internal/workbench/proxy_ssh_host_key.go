package workbench

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"time"

	"github.com/Lee-xeo/Claude-Cage/internal/managedproxy"
	"golang.org/x/crypto/ssh"
)

const proxySSHHostKeyPath = "/api/proxy/ssh-host-key"

var dialSSHHostKey = (&net.Dialer{}).DialContext

// The callback aborts key exchange before SSH requests user authentication.
// The observation is for the user to verify. It does not grant trust or save
// anything in the proxy configuration.
type observedSSHKey struct {
	HostKey     string `json:"host_key"`
	Fingerprint string `json:"fingerprint"`
}

func (*observedSSHKey) Error() string { return "SSH host key observed" }

func readSSHHostKey(ctx context.Context, addr netip.AddrPort) (*observedSSHKey, error) {
	raw, err := dialSSHHostKey(ctx, "tcp4", addr.String())
	if err != nil {
		return nil, err
	}
	defer raw.Close()
	stop := context.AfterFunc(ctx, func() { raw.Close() })
	defer stop()
	cfg := &ssh.ClientConfig{
		HostKeyAlgorithms: []string{
			ssh.KeyAlgoED25519, ssh.KeyAlgoECDSA256, ssh.KeyAlgoECDSA384, ssh.KeyAlgoECDSA521,
			ssh.KeyAlgoRSASHA512, ssh.KeyAlgoRSASHA256,
		},
		HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			return &observedSSHKey{
				HostKey:     strings.TrimSpace(string(ssh.MarshalAuthorizedKey(key))),
				Fingerprint: ssh.FingerprintSHA256(key),
			}
		},
	}
	_, _, _, err = ssh.NewClientConn(raw, addr.String(), cfg)
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	var key *observedSSHKey
	if !errors.As(err, &key) {
		return nil, errors.New("SSH host key unavailable")
	}
	return key, nil
}

func (s *Server) proxySSHHostKey(w http.ResponseWriter, r *http.Request) {
	if !s.approvalFromWindow(r) || s.clientOnly {
		http.Error(w, "请在本机 Cage 窗口中读取 SSH 服务器指纹", http.StatusForbidden)
		return
	}
	var in struct {
		Server string `json:"server"`
		Port   int    `json:"port"`
	}
	if !readJSON(w, r, &in, 1024) {
		return
	}
	in.Server = strings.TrimSpace(in.Server)
	if len(in.Server) > 253 || !nodeHostname.MatchString(in.Server) || in.Port < 1 || in.Port > 65535 {
		http.Error(w, "请填写公网 IPv4 地址或域名，端口应为 1–65535", http.StatusBadRequest)
		return
	}
	cfg, err := loadConfig(s.configPath)
	if err != nil {
		http.Error(w, "无法读取节点域名解析设置", http.StatusConflict)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 12*time.Second)
	defer cancel()
	ip, err := managedproxy.PublicNodeAddress(ctx, in.Server, cfg.BootstrapEndpoints())
	if errors.Is(err, managedproxy.ErrPublicNodeAddress) {
		http.Error(w, managedproxy.ErrPublicNodeAddress.Error(), http.StatusBadRequest)
		return
	}
	if err != nil {
		http.Error(w, "无法通过节点 DNS 解析公网 IPv4 地址，请检查域名和网络", http.StatusBadGateway)
		return
	}
	key, err := readSSHHostKey(ctx, netip.AddrPortFrom(ip, uint16(in.Port)))
	if err != nil {
		// Remote banners and SSH errors are untrusted. Never relay their text.
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			http.Error(w, "读取 SSH 服务器指纹超时，请检查地址、端口和网络", http.StatusGatewayTimeout)
			return
		}
		http.Error(w, "无法读取服务器指纹，请确认地址和端口提供 SSH 服务", http.StatusBadGateway)
		return
	}
	jsonReply(w, key)
}
