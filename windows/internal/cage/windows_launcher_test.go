package cage

import (
	"os"
	"path/filepath"
	"testing"
)

func TestWindowsDesktopLauncher(t *testing.T) {
	for _, tc := range []struct {
		name     string
		marked   bool
		custom   bool
		legacy   bool
		expected string
	}{
		{"official", false, false, true, "Cage.exe"},
		{"official ignores unrelated custom launcher", false, true, true, "Cage.exe"},
		{"marked new package", true, true, false, "Claude C++.exe"},
		{"marked new package prefers new launcher", true, true, true, "Claude C++.exe"},
		{"marked legacy package", true, false, true, "Cage.exe"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			app := t.TempDir()
			if err := os.Mkdir(filepath.Join(app, "resources"), 0700); err != nil {
				t.Fatal(err)
			}
			for name, present := range map[string]bool{
				filepath.Join("resources", "custom-profile"): tc.marked,
				"Claude C++.exe": tc.custom,
				"Cage.exe":       tc.legacy,
			} {
				if present {
					if err := os.WriteFile(filepath.Join(app, name), []byte("test only"), 0600); err != nil {
						t.Fatal(err)
					}
				}
			}
			if got, want := WindowsDesktopLauncher(app), filepath.Join(app, tc.expected); got != want {
				t.Fatalf("WindowsDesktopLauncher(%q) = %q, want %q", app, got, want)
			}
		})
	}
}
