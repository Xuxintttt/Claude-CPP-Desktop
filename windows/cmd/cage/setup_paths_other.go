//go:build !windows

package main

import (
	"errors"
	"io"
)

func setupPathsCommand(string, string, []string, io.Writer) error {
	return errors.New("仅支持 Windows 定制安装包")
}
