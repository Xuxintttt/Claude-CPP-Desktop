//go:build !windows

package workbench

import (
	"errors"
	"fmt"
	"os"
	"syscall"
)

func transferDirectoryID(path string) (string, error) {
	info, err := os.Lstat(path)
	if err != nil {
		return "", err
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok || !info.IsDir() {
		return "", errors.New("下载暂存必须使用真实目录")
	}
	return fmt.Sprintf("%x-%x", stat.Dev, stat.Ino), nil
}
