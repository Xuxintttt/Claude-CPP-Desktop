package main

import (
	"bytes"
	"golang.org/x/net/dns/dnsmessage"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestSupplementalDNS(t *testing.T) {
	engine := new(Engine)
	for _, v := range []struct {
		host string
		code dnsmessage.RCode
	}{
		{"claude.ai.", dnsmessage.RCodeServerFailure},
		{"api.anthropic.com.", dnsmessage.RCodeServerFailure},
		{"maliciousclaude.ai.", dnsmessage.RCodeRefused},
		{"claude.ai.example.com.", dnsmessage.RCodeRefused},
		{"example.com.", dnsmessage.RCodeRefused},
		{"localhost.", dnsmessage.RCodeRefused},
	} {
		name, err := dnsmessage.NewName(v.host)
		if err != nil {
			t.Fatal(err)
		}
		req := dnsmessage.Message{Header: dnsmessage.Header{ID: 60}, Questions: []dnsmessage.Question{{Name: name, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}}}
		raw, err := req.Pack()
		if err != nil {
			t.Fatal(err)
		}
		var answer dnsmessage.Message
		if answer.Unpack(engine.dnsResponse(raw)) != nil || answer.RCode != v.code || len(answer.Answers) != 0 || answer.ID != 60 || !answer.Response {
			t.Fatal("supplemental DNS request outside an open verified session", v.host)
		}
	}
	if len(engine.dnsResponse(nil)) > 0 || len(engine.dnsResponse(make([]byte, 6000))) > 0 {
		t.Fatal("bad message accepted")
	}
}
func TestLocalPAC(t *testing.T) {
	e := new(Engine)
	for _, v := range []struct {
		address, host string
		code          int
	}{
		{"/claude.pac", "127.0.0.1:38483", 200}, {"/claude.pac", "example.com", 403},
		{"/", "127.0.0.1:38483", 403}, {"/claude.pac?extra=1", "127.0.0.1:38483", 403},
	} {
		req := httptest.NewRequest("GET", v.address, nil)
		req.Host = v.host
		r := httptest.NewRecorder()
		e.serve(r, req, true)
		if r.Code != v.code {
			t.Fatalf("PAC route returned %d", r.Code)
		}
		if r.Code == 200 && (!bytes.Equal(r.Body.Bytes(), desktopPAC) || !strings.Contains(r.Body.String(), "PROXY 127.0.0.1:38483")) {
			t.Fatal("wrong PAC")
		}
	}
}
