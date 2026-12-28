package workbench

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
)

func TestProxySSHHostKeyNoAuthentication(t *testing.T) {
	s := testServer(t)
	_, private, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := ssh.NewSignerFromKey(private)
	if err != nil {
		t.Fatal(err)
	}
	var auth atomic.Bool
	config := &ssh.ServerConfig{
		NoClientAuth: true,
		NoClientAuthCallback: func(ssh.ConnMetadata) (*ssh.Permissions, error) {
			auth.Store(true)
			return nil, nil
		},
	}
	config.AddHostKey(signer)
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	done := make(chan error, 1)
	go func() {
		conn, err := listener.Accept()
		if err == nil {
			defer conn.Close()
			_ = conn.SetDeadline(time.Now().Add(3 * time.Second))
			_, _, _, err = ssh.NewServerConn(conn, config)
		}
		done <- err
	}()
	dial := dialSSHHostKey
	defer func() { dialSSHHostKey = dial }()
	dialSSHHostKey = func(ctx context.Context, network, address string) (net.Conn, error) {
		if network != "tcp4" || address != "192.0.2.42:2222" {
			t.Fatal("unexpected target", network, address)
		}
		return dial(ctx, network, listener.Addr().String())
	}
	w := configImportRequest(s, "POST", proxySSHHostKeyPath, `{"server":"192.0.2.42","port":2222}`, true)
	var result map[string]string
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &result) != nil ||
		len(result) != 2 || result["host_key"] != strings.TrimSpace(string(ssh.MarshalAuthorizedKey(signer.PublicKey()))) ||
		result["fingerprint"] != ssh.FingerprintSHA256(signer.PublicKey()) {
		t.Fatal(w.Code, w.Body.String())
	}
	select {
	case err := <-done:
		if err == nil || auth.Load() {
			t.Fatal("probe reached user authentication")
		}
	case <-time.After(4 * time.Second):
		t.Fatal("probe connection left open")
	}
}

func TestProxySSHHostKeyAccessAndValidation(t *testing.T) {
	s := testServer(t)
	old := dialSSHHostKey
	defer func() { dialSSHHostKey = old }()
	calls := 0
	dialSSHHostKey = func(context.Context, string, string) (net.Conn, error) {
		calls++
		return nil, errors.New("untrusted remote banner 192.0.2.42")
	}
	const valid = `{"server":"192.0.2.42","port":22}`
	if w := request(s, "POST", proxySSHHostKeyPath, s.origin, valid, false); w.Code != 401 {
		t.Fatal("anonymous", w.Code)
	}
	if w := configImportRequest(s, "POST", proxySSHHostKeyPath, valid, false); w.Code != 403 {
		t.Fatal("browser", w.Code)
	}
	r := httptest.NewRequest("POST", s.origin+proxySSHHostKeyPath, strings.NewReader(valid))
	r.Header.Set("Origin", s.origin)
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set(jobInitiatorHeader, jobInitiatorAgent)
	r.AddCookie(&http.Cookie{Name: s.cookieName(), Value: s.session})
	r.AddCookie(&http.Cookie{Name: s.cookieName() + "-desktop", Value: trustedViewProof(s.token)})
	w := httptest.NewRecorder()
	s.handler().ServeHTTP(w, r)
	if w.Code != 403 {
		t.Fatal("agent", w.Code)
	}
	for _, body := range []string{
		`{"server":"192.0.2.42","port":22,"password":"private-value"}`,
		`{"server":"192.0.2.42","port":22,"username":"private-value"}`,
		`{"server":"192.0.2.42","port":22,"private-key":"private-value"}`,
		`{"server":"ssh://user@host.example","port":22}`,
		`{"server":"localhost","port":22}`,
		`{"server":"127.1","port":22}`,
		`{"server":"192.168.1.1","port":22}`,
		`{"server":"169.254.169.254","port":22}`,
		`{"server":"::ffff:127.0.0.1","port":22}`,
		`{"server":"192.0.2.42","port":65536}`,
		`{"server":"192.0.2.42","port":0}`,
		valid + `{}`,
	} {
		w := configImportRequest(s, "POST", proxySSHHostKeyPath, body, true)
		if w.Code != 400 || strings.Contains(w.Body.String(), "private-value") {
			t.Fatalf("%q got %d, %q", body, w.Code, w.Body.String())
		}
	}
	if calls != 0 {
		t.Fatal("invalid requests reached the dialer")
	}
	w = configImportRequest(s, "POST", proxySSHHostKeyPath, valid, true)
	if w.Code != 502 || calls != 1 || strings.Contains(w.Body.String(), "untrusted") || strings.Contains(w.Body.String(), "192.0.2.42") {
		t.Fatal(w.Code, w.Body.String(), calls)
	}
}

func TestProxySSHHostKeyHandshakeCanceled(t *testing.T) {
	client, server := net.Pipe()
	defer server.Close()
	old := dialSSHHostKey
	defer func() { dialSSHHostKey = old }()
	dialSSHHostKey = func(context.Context, string, string) (net.Conn, error) { return client, nil }
	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	// Even a peer that never sends its banner must release the HTTP request.
	_ = client.SetDeadline(time.Now().Add(2 * time.Second))
	start := time.Now()
	_, err := readSSHHostKey(ctx, netip.MustParseAddrPort("192.0.2.42:22"))
	if !errors.Is(err, context.DeadlineExceeded) || time.Since(start) > time.Second {
		t.Fatal("stalled handshake did not stop promptly", err)
	}
}
