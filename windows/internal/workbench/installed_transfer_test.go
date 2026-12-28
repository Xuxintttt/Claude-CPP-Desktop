package workbench

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/Lee-xeo/Claude-Cage/internal/cage"
	"github.com/Lee-xeo/Claude-Cage/internal/host"
	"github.com/Lee-xeo/Claude-Cage/internal/paths"
)

func transferFixture(t *testing.T) (*Server, string) {
	t.Helper()
	home, err := paths.Resolve(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	profile := filepath.Join(home, "App", "Profile")
	if err = host.EnsurePrivateDir(profile); err != nil {
		t.Fatal(err)
	}
	return &Server{profile: profile}, filepath.Join(home, "文件", "暂存")
}

func TestInstalledTransferSurvivesRestartAndMapsDownloads(t *testing.T) {
	s, root := transferFixture(t)
	if err := InitializeTransfer(s.profile, root); err != nil {
		t.Fatal(err)
	}
	name := "示例.pdf"
	file := filepath.Join(root, "Downloads", name)
	if err := os.WriteFile(file, []byte("transfer"), 0600); err != nil {
		t.Fatal(err)
	}
	instance := cage.InstanceName(s.profile, root)
	for range 2 {
		if err := s.prepareEnvironment(); err != nil {
			t.Fatal(err)
		}
		if got, err := CheckTransfer(s.profile); err != nil || got != root || s.environmentDir() != root || cage.InstanceName(s.profile, root) != instance {
			t.Fatal("lost configured root or VM identity", got, err)
		}
		if _, err := s.projectWorkspace(root); err == nil {
			t.Fatal("the internal transfer directory became a project")
		}
	}
	const desktopID = "11111111-1111-1111-1111-111111111111"
	item := map[string]any{"id": desktopID, "name": name, "state": "saved", "path": guestPath(file)}
	s.rememberDesktopDownloads(map[string]any{"downloads": []any{item}})
	snapshot, _ := json.Marshal(map[string]any{"tabs": []any{}, "downloads": []browserDownloadInfo{{ID: testBrowserFileID, Name: name, Path: guestPath(file), State: "saved"}}})
	if _, err := s.browserStateForHost(snapshot); err != nil {
		t.Fatal(err)
	}
	for _, id := range []string{testBrowserFileID, desktopID} {
		if saved, err := readSavedDownload(s.profile, id); err != nil || saved.Path != file {
			t.Fatal("unexpected saved location", saved, err)
		}
	}
}

func TestInstalledTransferRefusesExistingAndUnsafePaths(t *testing.T) {
	s, root := transferFixture(t)
	if err := os.MkdirAll(root, 0700); err != nil {
		t.Fatal(err)
	}
	for _, path := range []string{root, root + " space", root + "{{", "relative", filepath.Join(s.profile, "private")} {
		if err := InitializeTransfer(s.profile, path); err == nil {
			t.Fatal("adopted unsafe directory", path)
		}
	}
	if entries, err := os.ReadDir(root); err != nil || len(entries) != 0 {
		t.Fatal("modified existing directory", err)
	}
	if err := writePrivate(filepath.Join(s.profile, "environment.json"), cage.EnvironmentRecord{Directory: root}); err != nil {
		t.Fatal(err)
	}
	if err := InitializeTransfer(s.profile, root+"2"); err == nil {
		t.Fatal("overwrote an existing profile")
	}
}

func TestInstalledTransferRefusesMissingOrReplacedPaths(t *testing.T) {
	for _, target := range []string{"root", "Downloads", "environment.json", installedTransferFile} {
		t.Run(target, func(t *testing.T) {
			s, root := transferFixture(t)
			if err := InitializeTransfer(s.profile, root); err != nil {
				t.Fatal(err)
			}
			path := filepath.Join(s.profile, target)
			switch target {
			case "root":
				path = root
			case "Downloads":
				path = filepath.Join(root, target)
			}
			if err := os.Rename(path, path+"-original"); err != nil {
				t.Fatal(err)
			}
			if err := s.prepareEnvironment(); err == nil {
				t.Fatal("missing path accepted")
			}
			if _, err := CheckTransfer(s.profile); err == nil {
				t.Fatal("missing path reported as ready")
			}
			if _, err := os.Stat(cage.DefaultEnvironmentDir(s.profile)); !os.IsNotExist(err) {
				t.Fatal("missing transfer silently fell back to default", err)
			}
			switch target {
			case "root", "Downloads":
				if err := os.MkdirAll(filepath.Join(root, "Downloads"), 0700); err != nil {
					t.Fatal(err)
				}
			case "environment.json":
				if err := writePrivate(path, cage.EnvironmentRecord{Directory: root}); err != nil {
					t.Fatal(err)
				}
			default:
				if err := writePrivate(path, transferPin{Directory: root}); err != nil {
					t.Fatal(err)
				}
			}
			if err := s.prepareEnvironment(); err == nil {
				t.Fatal("replacement accepted")
			}
		})
	}
}
