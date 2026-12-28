package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"
	"time"
)

const releaseURL = "https://downloads.claude.ai/releases/darwin/universal/19.56994.1/Claude-2725f49e33ce3f892f8eaae5d66e86c1209260b5.zip"
const releaseIndex = "https://downloads.claude.ai/releases/darwin/universal/RELEASES.json"
const releaseName = "Claude-19.56994.1-universal.zip"
const digestWanted = "078c6bf89f18f7174b26f31be14d6e5671c6d6ffc8ff56f40f096a74af9126d2"
const fileSize int64 = 415996499
const partSize int64 = 8 * 1024 * 1024

func hashOK(name string) bool {
	f, e := os.Open(name)
	if e != nil {
		return false
	}
	defer f.Close()
	h := sha256.New()
	n, e := io.Copy(h, io.LimitReader(f, fileSize+1))
	return e == nil && n == fileSize && fmt.Sprintf("%x", h.Sum(nil)) == digestWanted
}
func (g *Engine) fetch() {
	home, e := os.UserHomeDir()
	if e != nil {
		g.emit("download", "folder")
		return
	}
	dir := filepath.Join(home, "Library", "Application Support", "MiniCage", "Packages")
	if e = os.MkdirAll(dir, 0700); e != nil {
		g.emit("download", "folder")
		return
	}
	final := filepath.Join(dir, releaseName)
	if hashOK(final) {
		g.emit("download", "complete", "size", fileSize)
		return
	}
	if _, e = os.Lstat(final); e == nil {
		g.emit("download", "conflict")
		return
	}
	l := g.active.Load()
	if l == nil {
		g.emit("download", "offline")
		return
	}
	tr := l.transport()
	tr.DisableKeepAlives = false
	tr.MaxIdleConnsPerHost = 2
	defer tr.CloseIdleConnections()
	client := &http.Client{Transport: tr, Timeout: 170 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, e := client.Get(releaseIndex)
	if e != nil {
		g.emit("download", "index")
		return
	}
	var index struct {
		CurrentRelease string
		Releases       []struct{ UpdateTo struct{ URL string } }
	}
	e = json.NewDecoder(io.LimitReader(resp.Body, 2*1024*1024)).Decode(&index)
	resp.Body.Close()
	if e != nil || resp.StatusCode != 200 || index.CurrentRelease != "19.56994.1" || len(index.Releases) == 0 || index.Releases[0].UpdateTo.URL != releaseURL {
		g.emit("download", "new_release")
		return
	}
	parts := filepath.Join(dir, ".verified-download-19.56994.1")
	if e = os.MkdirAll(parts, 0700); e != nil {
		g.emit("download", "folder")
		return
	}
	var size atomic.Int64
	var failed atomic.Bool
	var wg sync.WaitGroup
	part := func(i int64) string { return filepath.Join(parts, fmt.Sprintf("%03d.part", i)) }
	for worker := int64(0); worker < 2; worker++ {
		wg.Add(1)
		go func(worker int64) {
			defer wg.Done()
			for i := worker; i*partSize < fileSize; i += 2 {
				if failed.Load() || g.active.Load() != l {
					failed.Store(true)
					return
				}
				start := i * partSize
				end := min(fileSize, (i+1)*partSize) - 1
				fn := part(i)
				n := end - start + 1
				st, e := os.Lstat(fn)
				ok := e == nil && st.Mode().IsRegular() && st.Size() == n
				for a := 0; a < 4 && !ok; a++ {
					if a > 0 {
						time.Sleep(time.Duration(a*2) * time.Second)
					}
					if g.active.Load() != l {
						failed.Store(true)
						return
					}
					req, _ := http.NewRequest("GET", releaseURL, nil)
					req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end))
					req.Header.Set("Accept-Encoding", "identity")
					resp, er := client.Do(req)
					if er != nil {
						continue
					}
					if resp.StatusCode != 206 || resp.Header.Get("Content-Range") != fmt.Sprintf("bytes %d-%d/%d", start, end, fileSize) {
						resp.Body.Close()
						continue
					}
					buf, er := io.ReadAll(io.LimitReader(resp.Body, n+1))
					resp.Body.Close()
					if er != nil || int64(len(buf)) != n {
						continue
					}
					f, er := os.CreateTemp(parts, ".incoming-")
					if er != nil {
						break
					}
					_, e1 := f.Write(buf)
					e2 := f.Close()
					if e1 == nil && e2 == nil && os.Rename(f.Name(), fn) == nil {
						ok = true
					} else {
						os.Remove(f.Name())
					}
				}
				if !ok {
					failed.Store(true)
					return
				}
				g.emit("download", "receiving", "bytes", size.Add(n), "size", fileSize)
			}
		}(worker)
	}
	wg.Wait()
	if failed.Load() {
		g.emit("download", "interrupted", "bytes", size.Load())
		return
	}
	f, e := os.CreateTemp(dir, ".assembling-")
	if e != nil {
		g.emit("download", "folder")
		return
	}
	defer os.Remove(f.Name())
	for i := int64(0); i*partSize < fileSize; i++ {
		p, err := os.Open(part(i))
		if err != nil {
			failed.Store(true)
			break
		}
		_, e = io.Copy(f, p)
		p.Close()
		if e != nil {
			failed.Store(true)
			break
		}
	}
	e = f.Close()
	if e != nil || failed.Load() || !hashOK(f.Name()) {
		g.emit("download", "hash_error")
		return
	}
	if os.Link(f.Name(), final) != nil {
		if !hashOK(final) {
			g.emit("download", "folder")
			return
		}
	}
	for i := int64(0); i*partSize < fileSize; i++ {
		os.Remove(part(i))
	}
	os.Remove(parts)
	g.emit("download", "complete", "size", fileSize)
}
func (g *Engine) standalone() {
	for attempt := 0; attempt < 5; attempt++ {
		if attempt > 0 {
			time.Sleep(time.Second * 6)
		}
		l, e := g.connect()
		if e != nil {
			g.emit("download", e.Error())
			if e.Error() == "entry_unreachable" || e.Error() == "handshake_timeout" {
				continue
			}
			return
		}
		go g.keep(l)
		ok, r := g.confirm(l, true)
		if r != "" {
			l.close()
			g.emit("download", r)
			if r == "unverified" {
				continue
			}
			return
		}
		g.emit("probe", "online", "matches", ok)
		g.active.Store(l)
		g.fetch()
		g.active.Store(nil)
		l.close()
		return
	}
}
