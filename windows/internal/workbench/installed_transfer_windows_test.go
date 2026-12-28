package workbench

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestInstalledTransferRejectsJunctionToOriginalDirectory(t *testing.T) {
	for _, target := range []string{"root", "Downloads", "parent"} {
		t.Run(target, func(t *testing.T) {
			s, root := transferFixture(t)
			if err := InitializeTransfer(s.profile, root); err != nil {
				t.Fatal(err)
			}
			path := root
			switch target {
			case "Downloads":
				path = filepath.Join(root, "Downloads")
			case "parent":
				path = filepath.Dir(root)
			}
			original := path + "-original"
			if err := os.Rename(path, original); err != nil {
				t.Fatal(err)
			}
			cmd := exec.Command("cmd.exe", "/d", "/v:off", "/c", "mklink", "/J", filepath.Base(path), filepath.Base(original))
			cmd.Dir = filepath.Dir(path)
			if out, err := cmd.CombinedOutput(); err != nil {
				t.Fatalf("create junction: %v %s", err, out)
			}
			if _, err := CheckTransfer(s.profile); err == nil {
				t.Fatal("accepted a reparse point even though the directory ID is unchanged")
			}
		})
	}
}
