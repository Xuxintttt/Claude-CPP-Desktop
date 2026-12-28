package managedproxy

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"github.com/miekg/dns"
)

func TestPublicNodeAddressPinsBootstrapResult(t *testing.T) {
	var queries atomic.Int32
	resolver := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		queries.Add(1)
		writeDNSAnswer(t, w, r, func(reply *dns.Msg) {
			reply.Answer[0].(*dns.A).A = net.ParseIP(r.URL.Path[1:]).To4()
		})
	}))
	defer resolver.Close()
	oldTransport, oldAddrs := dohTransport, localInterfaceAddrs
	defer func() { dohTransport, localInterfaceAddrs = oldTransport, oldAddrs }()
	dohTransport = resolver.Client().Transport.(*http.Transport)
	localInterfaceAddrs = func() ([]net.Addr, error) {
		return []net.Addr{&net.IPNet{IP: net.ParseIP("192.0.2.5").To4(), Mask: net.CIDRMask(24, 32)}}, nil
	}
	for _, server := range []string{
		"localhost", "inside.local", "0x7f000001", "0177.0.0.1", "127.1", "2130706433", "0.1.2.3",
		"10.0.0.2", "172.16.0.1", "100.64.0.5", "198.18.0.1", "192.0.2.5", "240.0.0.1", "::1",
	} {
		if ip, err := PublicNodeAddress(context.Background(), server, []string{resolver.URL + "/192.0.2.42"}); !errors.Is(err, ErrPublicNodeAddress) || ip.IsValid() {
			t.Errorf("accepted %q: %v %v", server, ip, err)
		}
	}
	if queries.Load() != 0 {
		t.Fatal("local or special address reached DNS")
	}
	for _, answer := range []string{"192.0.2.5", "127.0.0.1", "10.0.0.1", "169.254.169.254", "198.18.0.1", "100.64.0.1", "192.0.2.42"} {
		ip, err := PublicNodeAddress(context.Background(), "ssh.example", []string{resolver.URL + "/" + answer})
		if answer == "192.0.2.42" {
			if err != nil || ip.String() != answer {
				t.Fatalf("wrong resolved address: %v %v", ip, err)
			}
		} else if err == nil || ip.IsValid() {
			t.Errorf("accepted non-public DoH result %q", answer)
		}
	}
	if queries.Load() != 7 {
		t.Fatal("unexpected DNS query count", queries.Load())
	}
}
