package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Lee-xeo/Claude-Cage/internal/cage"
	"github.com/Lee-xeo/Claude-Cage/internal/paths"
)

func setupFixture(t *testing.T) (string, setupPaths) {
	t.Helper()
	// A conventional t.TempDir with this test's full name can itself exceed
	// Lima's socket limit, regardless of the directory selected for the VM.
	dir, err := os.MkdirTemp("", "c")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.RemoveAll(dir) })
	root, err := paths.Resolve(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("USERPROFILE", root)
	t.Setenv("APPDATA", filepath.Join(root, "AppData", "Roaming"))
	t.Setenv("LOCALAPPDATA", filepath.Join(root, "AppData", "Local"))
	app := filepath.Join(root, "a")
	if err := os.Mkdir(app, 0700); err != nil {
		t.Fatal(err)
	}
	return app, setupPaths{
		Profile:  filepath.Join(app, "Profile"),
		Transfer: filepath.Join(root, "new", "文件"),
		VM:       filepath.Join(root, "data", "VM 空间"),
	}
}

func TestSetupPathsInitAndReadBack(t *testing.T) {
	app, want := setupFixture(t)
	if err := cage.ValidateProfileLimaSocketPaths(want.Profile); errors.Is(err, cage.ErrLimaSocketPathTooLong) {
		t.Skip("set TMP to a shorter directory to exercise Lima storage")
	}
	var out bytes.Buffer
	initArgs := []string{"init", want.Transfer, want.VM}
	for _, args := range [][]string{initArgs, {"check"}} {
		out.Reset()
		if err := setupPathsCommand(app, filepath.Join(want.Profile, "config.json"), args, &out); err != nil {
			t.Fatal(err)
		}
		var got setupPaths
		if err := json.Unmarshal(out.Bytes(), &got); err != nil || got != want || bytes.Count(out.Bytes(), []byte("\n")) != 1 {
			t.Fatalf("unexpected %q response: %q (%v)", args[0], &out, err)
		}
	}
	vmPath, err := paths.Resolve(filepath.Join(want.Profile, "state"))
	if err != nil || vmPath != filepath.Join(want.VM, "state") {
		t.Fatalf("wrong VM junction %q (%v)", vmPath, err)
	}
	if transfer := cage.EnvironmentDir(want.Profile); transfer != want.Transfer {
		t.Fatalf("runtime sees transfer root %q", transfer)
	}
	if err := setupPathsCommand(app, "", initArgs, io.Discard); err == nil {
		t.Fatal("accepted repeat initialization")
	}
	marker := filepath.Join(want.VM, ".cage-storage-id")
	if err := os.WriteFile(marker, []byte("mismatch"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := setupPathsCommand(app, "", []string{"check"}, io.Discard); err == nil {
		t.Fatal("ignored invalid VM storage marker")
	}
}

func TestSetupPathsRejectsInvalidTargetsBeforeCreatingAnything(t *testing.T) {
	app, want := setupFixture(t)
	root := filepath.Dir(app)
	existing := filepath.Join(root, "existing")
	if err := os.Mkdir(existing, 0700); err != nil {
		t.Fatal(err)
	}
	initArgs := []string{"init", want.Transfer, want.VM}
	for _, test := range []struct {
		app    string
		config string
		args   []string
	}{
		{"", "", initArgs},
		{app, filepath.Join(root, "other", "config.json"), initArgs},
		{app, "", []string{"check"}},
		{app, "", []string{"init", "relative", want.VM}},
		{app, "", []string{"init", want.Transfer, existing}},
		{app, "", []string{"init", existing, want.VM}},
		{app, "", []string{"init", want.Transfer, filepath.Join(app, "vm")}},
		{app, "", []string{"init", want.Transfer, filepath.Join(want.Transfer, "vm")}},
		{app, "", []string{"init", filepath.Join(root, "has space"), want.VM}},
		{app, "", []string{"init", want.Transfer, filepath.Join(root, "AppData", "vm")}},
		{app, "", []string{"init", want.Transfer, filepath.Join(root, "vm.")}},
		{app, "", []string{"init", want.Transfer, filepath.Join(root, "CON")}},
		{app, "", []string{"init", want.Transfer, "\\\\invalid\\share\\vm"}},
		{app, "", []string{"init", want.Transfer, want.VM, "extra"}},
	} {
		var out bytes.Buffer
		err := setupPathsCommand(test.app, test.config, test.args, &out)
		if err == nil || out.Len() != 0 {
			t.Fatalf("accepted unsafe request %+v", test)
		}
		for _, dir := range []string{want.Profile, want.Transfer, want.VM} {
			if _, e := os.Lstat(dir); !os.IsNotExist(e) {
				t.Fatalf("unexpected side effect on %q for %+v", dir, test)
			}
		}
	}
	long := filepath.Join(root, strings.Repeat("a", 68))
	if err := setupPathsCommand(long, "", initArgs, io.Discard); !errors.Is(err, cage.ErrLimaSocketPathTooLong) {
		t.Fatalf("expected socket path length error, got %v", err)
	}
}

func TestSetupPathsCheckDoesNotRepairOrCreateFiles(t *testing.T) {
	app, want := setupFixture(t)
	if err := os.Mkdir(want.Profile, 0700); err != nil {
		t.Fatal(err)
	}
	if err := setupPathsCommand(app, "", []string{"init", want.Transfer, want.VM}, io.Discard); err == nil {
		t.Fatal("adopted an existing profile")
	}
	if err := setupPathsCommand(app, "", []string{"check"}, io.Discard); err == nil {
		t.Fatal("accepted empty profile")
	}
	if files, err := os.ReadDir(want.Profile); err != nil || len(files) != 0 {
		t.Fatalf("check wrote into existing profile: %v %v", files, err)
	}
	for _, name := range []string{"environment-storage.lock", "environment-storage-pending.json"} {
		if err := os.WriteFile(filepath.Join(want.Profile, name), []byte("untouched"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	if err := setupPathsCommand(app, "", []string{"check"}, io.Discard); err == nil || !strings.Contains(err.Error(), "迁移未完成") {
		t.Fatalf("check attempted storage access before checking the pending journal: %v", err)
	}
}
