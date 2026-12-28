package main

import (
	"context"
	"encoding/binary"
	"golang.org/x/net/dns/dnsmessage"
	"io"
	"net"
	"net/netip"
	"strings"
	"time"
)

// Only supplemental macOS lookups for the desktop domains are accepted. A/IN
// uses the same verified, SSH-contained DoH resolver. No upstream UDP or AAAA.
func routedDomain(h string) bool {
	h = strings.ToLower(strings.TrimSuffix(h, "."))
	if !publicHost(h) {
		return false
	}
	for _, s := range []string{"claude.com", "anthropic.com", "claude.ai", "claudeusercontent.com", "claudeusercontent.net", "claude.site", "claudeassets.com", "anthropicusercontent.com", "claudeusercontent.ai", "hcaptcha.com", "hcaptcha.net", "challenges.cloudflare.com"} {
		if h == s || strings.HasSuffix(h, "."+s) {
			return true
		}
	}
	return false
}
func (g *Engine) dnsResponse(buf []byte) []byte {
	var request dnsmessage.Message
	if len(buf) > 4096 || request.Unpack(buf) != nil || len(request.Questions) != 1 || request.Response || request.OpCode != 0 {
		return nil
	}
	q := request.Questions[0]
	h := strings.ToLower(strings.TrimSuffix(q.Name.String(), "."))
	resp := dnsmessage.Message{Header: dnsmessage.Header{ID: request.ID, Response: true, RecursionAvailable: true, RecursionDesired: request.RecursionDesired}, Questions: request.Questions}
	l := g.active.Load()
	switch {
	case q.Class != dnsmessage.ClassINET || !routedDomain(h):
		resp.RCode = dnsmessage.RCodeRefused
	case l == nil || !g.desktop.Load():
		resp.RCode = dnsmessage.RCodeServerFailure
	case q.Type == dnsmessage.TypeA:
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		ips, e := l.dns.lookup(ctx, h)
		if e != nil || g.active.Load() != l || !g.desktop.Load() {
			resp.RCode = dnsmessage.RCodeServerFailure
			break
		}
		for i, v := range ips {
			if i >= 8 {
				break
			}
			a, e := netip.ParseAddr(v)
			if e != nil || !a.Is4() || !publicHost(v) {
				continue
			}
			resp.Answers = append(resp.Answers, dnsmessage.Resource{Header: dnsmessage.ResourceHeader{Name: q.Name, Type: dnsmessage.TypeA, Class: q.Class, TTL: 5}, Body: &dnsmessage.AResource{A: a.As4()}})
		}
		if len(resp.Answers) == 0 {
			resp.RCode = dnsmessage.RCodeServerFailure
		} else {
			g.localDNS.Add(1)
		}
	default:
		// Standard NOERROR / NODATA. In particular, the protected path is IPv4-only.
	}
	data, _ := resp.Pack()
	return data
}
func (g *Engine) startDNS() (func(), error) {
	const addr = "127.0.0.1:38484"
	udp, e := net.ListenPacket("udp4", addr)
	if e != nil {
		return nil, e
	}
	tcp, e := net.Listen("tcp4", addr)
	if e != nil {
		udp.Close()
		return nil, e
	}
	gate := make(chan struct{}, 32)
	go func() {
		for {
			buf := make([]byte, 4097)
			n, remote, e := udp.ReadFrom(buf)
			if e != nil {
				return
			}
			select {
			case gate <- struct{}{}:
			default:
				continue
			}
			go func() {
				defer func() { <-gate }()
				reply := g.dnsResponse(buf[:n])
				if len(reply) > 0 {
					_, _ = udp.WriteTo(reply, remote)
				}
			}()
		}
	}()
	go func() {
		for {
			c, e := tcp.Accept()
			if e != nil {
				return
			}
			select {
			case gate <- struct{}{}:
			default:
				c.Close()
				continue
			}
			go func() {
				defer func() { <-gate }()
				defer c.Close()
				_ = c.SetDeadline(time.Now().Add(8 * time.Second))
				var header [2]byte
				if _, err := io.ReadFull(c, header[:]); err != nil {
					return
				}
				n := binary.BigEndian.Uint16(header[:])
				if n > 4096 {
					return
				}
				data := make([]byte, n)
				if _, err := io.ReadFull(c, data); err != nil {
					return
				}
				out := g.dnsResponse(data)
				if len(out) == 0 {
					return
				}
				binary.BigEndian.PutUint16(header[:], uint16(len(out)))
				_, _ = c.Write(append(header[:], out...))
			}()
		}
	}()
	return func() { udp.Close(); tcp.Close() }, nil
}
