// Mac-specific network transport. Credentials arrive via one private pipe, never argv or disk.
// The only physical TCP dial is to the pinned SSH server. Application DNS is remote.
package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"golang.org/x/crypto/ssh"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
)

//go:embed claude.pac
var desktopPAC []byte

type Profile struct {
	Server                         string
	Port                           int
	Login, Password, Hostkey, Exit string
}
type link struct {
	s    *ssh.Client
	stop chan struct{}
	once sync.Once
	dns  *resolver
}

func (l *link) close() {
	l.once.Do(func() {
		close(l.stop)
		l.s.Close()
		if l.dns != nil {
			l.dns.close()
		}
	})
}

type Engine struct {
	localDNS                         atomic.Int64
	p                                Profile
	key                              ssh.PublicKey
	active                           atomic.Pointer[link]
	auth, failures, native, up, down atomic.Int64

	total, blocked, checks, reconnects atomic.Int64
	notify                             chan bool
	desktop                            atomic.Bool
	token                              string
	print                              sync.Mutex
}

func (g *Engine) emit(kind, status string, fields ...any) {
	m := map[string]any{"kind": kind, "status": status, "time": time.Now().UTC().Format(time.RFC3339), "connections": g.total.Load(), "blocked": g.blocked.Load(), "checks": g.checks.Load(), "connects": g.reconnects.Load()}
	m["supplementalDNS"] = g.localDNS.Load()
	m["authChallenges"] = g.auth.Load()
	m["networkErrors"] = g.failures.Load()
	m["native"] = g.native.Load()
	m["uploaded"] = g.up.Load()
	m["received"] = g.down.Load()
	if l := g.active.Load(); l != nil && l.dns != nil {
		m["doh"] = l.dns.count.Load()
		m["dnsErrors"] = l.dns.errors.Load()
		m["cache"] = l.dns.hits.Load()
	}
	for i := 0; i+1 < len(fields); i += 2 {
		m[fields[i].(string)] = fields[i+1]
	}
	g.print.Lock()
	defer g.print.Unlock()
	_ = json.NewEncoder(os.Stdout).Encode(m)
}
func publicHost(h string) bool {
	h = strings.TrimSuffix(strings.ToLower(h), ".")
	if a, e := netip.ParseAddr(h); e == nil {
		if !a.Is4() {
			return false
		}
		if !a.Is4() || a.IsPrivate() || !a.IsGlobalUnicast() || a.IsLoopback() {
			return false
		}
		for _, s := range []string{"0.0.0.0/8", "100.64.0.0/10", "169.254.0.0/16", "198.18.0.0/15", "240.0.0.0/4", "192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24", "192.0.0.0/24", "192.88.99.0/24"} {
			if netip.MustParsePrefix(s).Contains(a) {
				return false
			}
		}
		return true
	}
	if len(h) < 4 || len(h) > 253 || !strings.Contains(h, ".") {
		return false
	}
	for _, s := range []string{".lan", ".local", ".localhost", ".internal", ".home", ".invalid", ".arpa", ".test"} {
		if strings.HasSuffix(h, s) {
			return false
		}
	}
	last := h[strings.LastIndexByte(h, '.')+1:]
	if len(last) < 2 || last[0] < 'a' || last[0] > 'z' {
		return false
	}
	for _, l := range strings.Split(h, ".") {
		if len(l) == 0 || len(l) > 63 || l[0] == '-' || l[len(l)-1] == '-' {
			return false
		}
		for _, v := range l {
			if !(v == '-' || v >= 'a' && v <= 'z' || v >= '0' && v <= '9') {
				return false
			}
		}
	}
	return true
}
func destOK(addr string) bool {
	h, p, e := net.SplitHostPort(addr)
	return e == nil && p == "443" && publicHost(h)
}
func (g *Engine) setup() error {
	k, _, _, tail, err := ssh.ParseAuthorizedKey([]byte(g.p.Hostkey))
	a, e := netip.ParseAddr(g.p.Server)
	b, f := netip.ParseAddr(g.p.Exit)
	if err != nil || e != nil || f != nil || !a.Is4() || !b.Is4() || !publicHost(g.p.Server) || !publicHost(g.p.Exit) || a == b || g.p.Port != 22 || len(tail) > 0 || k.Type() != ssh.KeyAlgoED25519 || g.p.Login == "" || g.p.Password == "" {
		return errors.New("profile")
	}
	g.key = k
	return nil
}
func (g *Engine) connect() (*link, error) {
	addr := net.JoinHostPort(g.p.Server, "22")
	c, e := net.DialTimeout("tcp4", addr, 10*time.Second)
	if e != nil {
		return nil, errors.New("entry_unreachable")
	}
	_ = c.SetDeadline(time.Now().Add(15 * time.Second))
	mismatch := false
	cfg := &ssh.ClientConfig{User: g.p.Login, Auth: []ssh.AuthMethod{ssh.Password(g.p.Password)}, HostKeyAlgorithms: []string{ssh.KeyAlgoED25519}, HostKeyCallback: func(h string, a net.Addr, k ssh.PublicKey) error {
		err := ssh.FixedHostKey(g.key)(h, a, k)
		mismatch = err != nil
		return err
	}}
	cc, chs, req, e := ssh.NewClientConn(c, addr, cfg)
	if e != nil {
		c.Close()
		if mismatch {
			return nil, errors.New("host_key_changed")
		}
		if strings.Contains(e.Error(), "unable to authenticate") {
			return nil, errors.New("authentication_failed")
		}
		return nil, errors.New("handshake_timeout")
	}
	_ = c.SetDeadline(time.Time{})
	l := &link{s: ssh.NewClient(cc, chs, req), stop: make(chan struct{})}
	l.dns = makeResolver(l)
	go func() { _ = l.s.Wait(); l.close() }()
	g.reconnects.Add(1)
	return l, nil
}
func (l *link) transport() *http.Transport {
	return &http.Transport{Proxy: nil, DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
		if !destOK(address) {
			return nil, errors.New("blocked")
		}
		return l.dial(ctx, address)
	}, TLSClientConfig: &tls.Config{MinVersion: tls.VersionTLS12}, TLSHandshakeTimeout: 12 * time.Second, DisableKeepAlives: true, ResponseHeaderTimeout: 18 * time.Second}
}
func (l *link) ip(url string) string {
	c := &http.Client{Transport: l.transport(), Timeout: 15 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, e := c.Get(url)
	if e != nil {
		return ""
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return ""
	}
	raw, e := io.ReadAll(io.LimitReader(resp.Body, 90))
	if e != nil {
		return ""
	}
	a, e := netip.ParseAddr(strings.TrimSpace(string(raw)))
	if e != nil {
		return ""
	}
	return a.String()
}
func (g *Engine) confirm(l *link, first bool) (int, string) {
	answers := make(chan string, 2)
	g.checks.Add(1)
	one := func(url string) {
		a := l.ip(url)
		if first && a == "" {
			select {
			case <-time.After(550 * time.Millisecond):
				a = l.ip(url)
			case <-l.stop:
			}
		}
		answers <- a
	}
	go one("https://api.ipify.org/")
	go one("https://api64.ipify.org/")
	ok := 0
	for i := 0; i < 2; i++ {
		a := <-answers
		if a != "" && a != g.p.Exit {
			return 0, "exit_mismatch"
		}
		if a == g.p.Exit {
			ok++
		}
	}
	if ok != 2 {
		return ok, "unverified"
	}
	return ok, ""
}
func (g *Engine) keep(l *link) {
	t := time.NewTicker(17 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-t.C:
			done := make(chan error, 1)
			go func() { _, _, e := l.s.SendRequest("keepalive@openssh.com", true, nil); done <- e }()
			select {
			case e := <-done:
				if e != nil {
					l.close()
					return
				}
			case <-time.After(10 * time.Second):
				l.close()
				return
			case <-l.stop:
				return
			}
		case <-l.stop:
			return
		}
	}
}
func (g *Engine) maintain() {
	back := 2 * time.Second
	for {
		started := time.Now()
		g.emit("link", "connecting")
		l, err := g.connect()
		reason := ""
		n := 0
		if err != nil {
			reason = err.Error()
		} else {
			go g.keep(l)
			n, reason = g.confirm(l, true)
		}
		if reason == "" {
			back = 2 * time.Second
			select {
			case <-l.stop:
				g.emit("link", "disconnected")
				time.Sleep(2 * time.Second)
				continue
			default:
			}
			g.active.Store(l)
			g.emit("link", "online", "matches", n, "ms", time.Since(started).Milliseconds(), "exit", g.p.Exit)
			t := time.NewTicker(60 * time.Second)
			for reason == "" {
				select {
				case <-l.stop:
					reason = "disconnected"
				case <-t.C:
					n, reason = g.confirm(l, false)
					if reason == "" {
						g.emit("check", "online", "matches", n, "exit", g.p.Exit)
					}
				case <-g.notify:
					reason = "recheck"
				}
			}
			t.Stop()
		}
		g.active.Store(nil)
		if l != nil {
			l.close()
		}
		g.emit("link", reason)
		if reason == "host_key_changed" || reason == "exit_mismatch" || reason == "authentication_failed" {
			<-g.notify
			continue
		}
		select {
		case <-time.After(back):
		case <-g.notify:
		}
		if back < 24*time.Second {
			back = min(24*time.Second, back*2)
		}
	}
}
func (g *Engine) ServeHTTP(w http.ResponseWriter, r *http.Request) { g.serve(w, r, false) }
func allowedDesktop(addr string) bool {
	h, p, err := net.SplitHostPort(addr)
	if err != nil || p != "443" {
		return false
	}
	return routedDomain(h) || h == "api.ipify.org" || h == "api64.ipify.org"
}
func (g *Engine) serve(w http.ResponseWriter, r *http.Request, desktop bool) {
	deny := func(code int) {
		switch {
		case code == 407 && r.Header.Get("Proxy-Authorization") == "":
			g.auth.Add(1)
		case code == 502:
			g.failures.Add(1)
		default:
			g.blocked.Add(1)
		}
		w.Header().Set("Connection", "close")
		http.Error(w, "Unavailable", code)
	}
	if desktop && (r.Method == "GET" || r.Method == "HEAD") && r.Host == "127.0.0.1:38483" && r.RequestURI == "/claude.pac" {
		w.Header().Set("Content-Type", "application/x-ns-proxy-autoconfig")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Content-Length", fmt.Sprint(len(desktopPAC)))
		w.WriteHeader(http.StatusOK)
		if r.Method == "GET" {
			_, _ = w.Write(desktopPAC)
		}
		return
	}
	if desktop && (!g.desktop.Load() || !allowedDesktop(r.Host)) {
		deny(403)
		return
	}
	if !desktop && (g.token == "" || subtle.ConstantTimeCompare([]byte(r.Header.Get("Proxy-Authorization")), []byte("Basic "+base64.StdEncoding.EncodeToString([]byte("local:"+g.token)))) != 1) {
		w.Header().Set("Proxy-Authenticate", "Basic realm=\"Private transport\"")
		deny(407)
		return
	}
	if r.Method != "CONNECT" || !destOK(r.Host) {
		deny(403)
		return
	}
	l := g.active.Load()
	if l == nil {
		deny(503)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 16*time.Second)
	defer cancel()
	up, e := l.dial(ctx, r.Host)
	if e != nil {
		deny(502)
		return
	}
	defer up.Close()
	if g.active.Load() != l || (desktop && !g.desktop.Load()) {
		deny(503)
		return
	}
	conn, rw, e := w.(http.Hijacker).Hijack()
	if e != nil {
		return
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Time{})
	_, e = rw.WriteString("HTTP/1.1 200 Connection Established\r\n\r\n")
	if e != nil || rw.Flush() != nil {
		return
	}
	g.total.Add(1)
	if desktop {
		g.native.Add(1)
	}
	finished := make(chan bool, 2)
	go func() { n, _ := io.Copy(up, rw.Reader); g.up.Add(n); finished <- true }()
	go func() { n, _ := io.Copy(conn, up); g.down.Add(n); finished <- true }()
	select {
	case <-finished:
	case <-l.stop:
	}
}
func (g *Engine) smoke() {
	l, e := g.connect()
	if e != nil {
		g.emit("probe", e.Error())
		return
	}
	defer l.close()
	n, err := g.confirm(l, true)
	g.emit("probe", "verified", "matches", n, "problem", err)
	if err != "" {
		return
	}
	for _, u := range []string{"https://ip.coffee/", "https://ipnet.coffee/ip", "https://claude.com/download", "https://claude.ai/api/desktop/darwin/universal/dmg/latest/redirect"} {
		req, _ := http.NewRequest("GET", u, nil)
		c := &http.Client{Transport: l.transport(), Timeout: 20 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
		res, ex := c.Do(req)
		if ex != nil {
			g.emit("web", "unreachable", "url", u, "error", fmt.Sprintf("%.160s", ex.Error()))
			continue
		}
		res.Body.Close()
		h := ""
		path := ""
		if loc, e := url.Parse(res.Header.Get("Location")); e == nil {
			h = loc.Host
			path = loc.Path
		}
		g.emit("web", "response", "url", u, "code", res.StatusCode, "next", h, "path", path)
	}
}
func main() {
	g := &Engine{notify: make(chan bool, 1)}
	reader := bufio.NewReader(os.Stdin)
	line, e := reader.ReadBytes('\n')
	if e != nil || len(line) > 16384 || json.Unmarshal(line, &g.p) != nil || g.setup() != nil {
		g.emit("fatal", "profile")
		return
	}
	clear(line)
	if len(os.Args) == 2 && os.Args[1] == "--probe" {
		g.smoke()
		return
	}
	if len(os.Args) == 2 && os.Args[1] == "--fetch" {
		g.standalone()
		return
	}
	var fetching atomic.Bool
	var b [24]byte
	if _, e = rand.Read(b[:]); e != nil {
		return
	}
	g.token = base64.RawURLEncoding.EncodeToString(b[:])
	ln, e := net.Listen("tcp4", "127.0.0.1:0")
	if e != nil {
		g.emit("fatal", "bind")
		return
	}
	defer ln.Close()
	side, e := net.Listen("tcp4", "127.0.0.1:38483")
	if e != nil {
		g.emit("fatal", "bind")
		return
	}
	defer side.Close()
	clean, err := g.startDNS()
	if err != nil {
		g.emit("fatal", "dns_bind")
		return
	}
	defer clean()
	extra := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { g.serve(w, r, true) }), ReadHeaderTimeout: 6 * time.Second, MaxHeaderBytes: 32768}
	go func() {
		if extra.Serve(side) != nil {
			os.Exit(2)
		}
	}()
	g.emit("ready", "offline", "appPort", side.Addr().(*net.TCPAddr).Port, "port", ln.Addr().(*net.TCPAddr).Port, "token", g.token)
	server := &http.Server{Handler: g, ReadHeaderTimeout: 6 * time.Second, MaxHeaderBytes: 32768}
	go func() {
		if e := server.Serve(ln); e != nil {
			os.Exit(0)
		}
	}()
	go g.maintain()
	go func() {
		for {
			line, err := reader.ReadString('\n')
			if err != nil {
				os.Exit(0)
			}
			switch strings.TrimSpace(line) {
			case "reconnect":
				select {
				case g.notify <- true:
				default:
				}
			case "enableDesktop":
				g.desktop.Store(true)
				g.emit("desktop", "enabled")
			case "disableDesktop":
				g.desktop.Store(false)
				g.emit("desktop", "disabled")
			case "dropTest":
				if l := g.active.Load(); l != nil {
					l.close()
				}
			case "stop":
				os.Exit(0)
			case "download":
				if fetching.CompareAndSwap(false, true) {
					go func() { defer fetching.Store(false); g.fetch() }()
				}
			case "stats":
				g.emit("stats", "running")
			}
		}
	}()
	death := make(chan os.Signal, 1)
	signal.Notify(death, syscall.SIGINT, syscall.SIGTERM)
	<-death
}
