package main

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Requests reach the resolver only inside the authenticated transport. No macOS resolver,
// UDP, DNS search domains or potentially private forward destinations are allowed.
type record struct {
	ip    []string
	until time.Time
}
type resolver struct {
	mu      sync.Mutex
	clients [2]*http.Client
	cache   map[string]record
	waiting map[string]chan struct{}
	count   atomic.Int64
	hits    atomic.Int64
	errors  atomic.Int64
}

func makeResolver(l *link) *resolver {
	d := &resolver{cache: make(map[string]record), waiting: make(map[string]chan struct{})}
	for i, addr := range []string{"1.1.1.1:443", "1.0.0.1:443"} {
		tr := &http.Transport{Proxy: nil, ForceAttemptHTTP2: true, MaxConnsPerHost: 4, MaxIdleConnsPerHost: 4, IdleConnTimeout: 45 * time.Second,
			DialContext: func(ctx context.Context, _, host string) (net.Conn, error) {
				if host != "cloudflare-dns.com:443" {
					return nil, errors.New("fixed_resolver")
				}
				return l.s.DialContext(ctx, "tcp", addr)
			},
			TLSClientConfig:     &tls.Config{MinVersion: tls.VersionTLS12, ServerName: "cloudflare-dns.com"},
			TLSHandshakeTimeout: 5 * time.Second, ResponseHeaderTimeout: 5 * time.Second}
		d.clients[i] = &http.Client{Transport: tr, Timeout: 7 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	}
	return d
}
func (d *resolver) close() {
	for _, c := range d.clients {
		c.CloseIdleConnections()
	}
}

var noAddress = errors.New("no_public_ipv4")

type dnsResult struct {
	Status   int
	TC       bool
	Question []struct {
		Name string
		Type int
	}
	Answer []struct {
		Name      string
		Type, TTL int
		Data      string
	}
}

func readIPv4(h string, body io.Reader) (record, error) {
	var r dnsResult
	if json.NewDecoder(io.LimitReader(body, 65536)).Decode(&r) != nil || r.Status != 0 || r.TC || len(r.Question) != 1 || r.Question[0].Type != 1 || !strings.EqualFold(strings.TrimSuffix(r.Question[0].Name, "."), h) {
		return record{}, noAddress
	}
	ttl := 180
	var ips []string
	permitted := map[string]bool{h: true}
	for _, a := range r.Answer {
		name := strings.ToLower(strings.TrimSuffix(a.Name, "."))
		if !permitted[name] {
			continue
		}
		if a.Type == 5 {
			cname := strings.ToLower(strings.TrimSuffix(a.Data, "."))
			if !publicHost(cname) {
				return record{}, noAddress
			}
			permitted[cname] = true
			ttl = min(ttl, a.TTL)
		} else if a.Type == 1 {
			ip, e := netip.ParseAddr(a.Data)
			if e != nil || !ip.Is4() || !publicHost(ip.String()) {
				return record{}, noAddress
			}
			ips = append(ips, ip.String())
			ttl = min(ttl, a.TTL)
		}
	}
	if len(ips) == 0 {
		return record{}, noAddress
	}
	return record{ip: ips, until: time.Now().Add(time.Duration(max(0, ttl)) * time.Second)}, nil
}
func (d *resolver) fetch(ctx context.Context, h string) (record, error) {
	for _, c := range d.clients {
		if ctx.Err() != nil {
			return record{}, ctx.Err()
		}
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, "https://cloudflare-dns.com/dns-query?name="+url.QueryEscape(h)+"&type=A", nil)
		req.Header.Set("Accept", "application/dns-json")
		r, e := c.Do(req)
		if e != nil {
			continue
		}
		if r.StatusCode != 200 {
			r.Body.Close()
			continue
		}
		res, e := readIPv4(h, r.Body)
		r.Body.Close()
		if e == nil {
			d.count.Add(1)
			return res, nil
		}
	}
	d.errors.Add(1)
	return record{}, noAddress
}
func (d *resolver) lookup(ctx context.Context, h string) ([]string, error) {
	h = strings.ToLower(strings.TrimSuffix(h, "."))
	if !publicHost(h) {
		return nil, noAddress
	}
	if ip, err := netip.ParseAddr(h); err == nil && ip.Is4() {
		return []string{ip.String()}, nil
	}
	for {
		d.mu.Lock()
		if r, ok := d.cache[h]; ok && time.Now().Before(r.until) {
			d.hits.Add(1)
			d.mu.Unlock()
			return r.ip, nil
		}
		if done, ok := d.waiting[h]; ok {
			d.mu.Unlock()
			select {
			case <-ctx.Done():
				return nil, ctx.Err()
			case <-done:
			}
			continue
		}
		if len(d.waiting) >= 128 {
			d.mu.Unlock()
			return nil, noAddress
		}
		done := make(chan struct{})
		d.waiting[h] = done
		d.mu.Unlock()
		r, e := d.fetch(ctx, h)
		d.mu.Lock()
		if e == nil {
			if len(d.cache) > 1024 {
				d.cache = make(map[string]record)
			}
			d.cache[h] = r
		}
		delete(d.waiting, h)
		close(done)
		d.mu.Unlock()
		return r.ip, e
	}
}

func (l *link) dial(ctx context.Context, addr string) (net.Conn, error) {
	if !destOK(addr) {
		return nil, noAddress
	}
	h, p, _ := net.SplitHostPort(addr)
	ips, e := l.dns.lookup(ctx, h)
	if e != nil {
		return nil, e
	}
	for i, ip := range ips {
		if i >= 3 || ctx.Err() != nil {
			break
		}
		select {
		case <-l.stop:
			return nil, net.ErrClosed
		default:
		}
		attempt, cancel := context.WithTimeout(ctx, 6*time.Second)
		c, err := l.s.DialContext(attempt, "tcp", net.JoinHostPort(ip, p))
		cancel()
		if err == nil {
			return c, nil
		}
	}
	return nil, errors.New("remote_unreachable")
}
