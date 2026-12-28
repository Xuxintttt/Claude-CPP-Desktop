package main

import (
	"encoding/base64"

	"net/http/httptest"
	"strings"
	"testing"
)

func TestDestinations(t *testing.T) {
	for _, dest := range []string{
		"127.0.0.1:443", "10.0.0.2:443", "100.64.0.1:443", "192.168.0.1:443", "169.254.169.254:443",
		"[::1]:443", "[::ffff:101.10.1.2]:443", "[2606:4700:4700::1111]:443", "0.0.0.0:443",
		"192.0.2.4:443", "224.0.0.1:443", "192.168.0.1.:443", "a.internal:443", "x.local:443", "xy.localhost:443",
		"bad..label.com:443", "*domain.com:443", "ipnet.coffee:80", "claude.ai:53", "claude.ai:22", "claude.ai:853",
		"foo@claude.ai:443", "example.com:65536", "0x7f000001:443", "2130706433:443", "127.1:443"} {
		if destOK(dest) {
			t.Errorf("unsafe %q", dest)
		}
	}
	for _, dest := range []string{"claude.ai:443", "api64.ipify.org:443", "js.hcaptcha.com:443", "www.anthropic.com:443"} {
		if !destOK(dest) || !allowedDesktop(dest) {
			t.Errorf("required %q", dest)
		}
	}
	for _, v := range []string{"claude.ai.example.com:443", "evilclaude.ai:443", "sub.api.ipify.org:443", "ipnet.coffee:443", "127.0.0.1:443", "claude.ai:80", "[::1]:443"} {
		if allowedDesktop(v) {
			t.Error(v)
		}
	}
}
func TestResolverFilter(t *testing.T) {
	for _, sample := range []struct {
		response string
		want     bool
	}{
		{`{"Status":0,"Question":[{"name":"a.example.com","type":1}],"Answer":[{"name":"a.example.com","type":1,"data":"1.1.1.1","TTL":60}]}`, true},
		{`{"Status":0,"Question":[{"name":"a.example.com","type":1}],"Answer":[{"name":"a.example.com","type":5,"data":"b.example.com"},{"name":"b.example.com","type":1,"data":"1.1.1.1","TTL":60}]}`, true},
		{`{"Status":0,"Question":[{"name":"a.example.com","type":1}],"Answer":[{"name":"a.example.com","type":1,"data":"127.0.0.1","TTL":60}]}`, false},
		{`{"Status":0,"Question":[{"name":"a.example.com","type":1}],"Answer":[{"name":"b.example.com","type":1,"data":"1.1.1.1","TTL":60}]}`, false},
		{`{"Status":0,"Question":[{"name":"a.example.com","type":1}],"Answer":[{"name":"a.example.com","type":28,"data":"2606:4700:4700::1111","TTL":60}]}`, false},
		{`{"Status":0,"Question":[{"name":"other.example.com","type":1}],"Answer":[{"name":"a.example.com","type":1,"data":"1.1.1.1","TTL":60}]}`, false},
		{"", false}} {
		_, e := readIPv4("a.example.com", strings.NewReader(sample.response))
		if (e == nil) != sample.want {
			t.Fatal("resolver response validation")
		}
	}
}
func TestClosedProxy(t *testing.T) {
	e := new(Engine)
	e.token = "only-test"
	for _, tst := range []struct {
		desktop, enabled   bool
		auth, method, host string
		status             int
	}{
		{false, false, "", "CONNECT", "claude.ai:443", 407},
		{false, false, "wrong", "CONNECT", "claude.ai:443", 407},
		{false, false, "only-test", "CONNECT", "claude.ai:443", 503},
		{false, false, "only-test", "POST", "claude.ai:443", 403},
		{false, false, "only-test", "CONNECT", "127.0.0.1:443", 403},
		{true, false, "", "CONNECT", "claude.ai:443", 403},
		{true, true, "", "CONNECT", "claude.ai:443", 503},
		{true, true, "", "CONNECT", "example.com:443", 403},
	} {
		e.desktop.Store(tst.enabled)
		req := httptest.NewRequest(tst.method, "https://example.com", nil)
		req.Host = tst.host
		if tst.auth != "" {
			req.Header.Set("Proxy-Authorization", "Basic "+base64.StdEncoding.EncodeToString([]byte("local:"+tst.auth)))
		}
		r := httptest.NewRecorder()
		e.serve(r, req, tst.desktop)
		if r.Code != tst.status {
			t.Error(r.Code, tst.status)
		}
	}
	if e.auth.Load() != 1 {
		t.Fatal("challenge accounting")
	}
}
func TestRejectMalformedProfile(t *testing.T) {
	g := new(Engine)
	if g.setup() == nil {
		t.Fatal("uninitialized profile accepted")
	}
}
