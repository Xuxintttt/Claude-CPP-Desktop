package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/Lee-xeo/Claude-Cage/internal/cage"
	"github.com/Lee-xeo/Claude-Cage/internal/host"
	"github.com/Lee-xeo/Claude-Cage/internal/mounts"
	"github.com/Lee-xeo/Claude-Cage/internal/paths"
	"github.com/Lee-xeo/Claude-Cage/internal/workbench"
	"golang.org/x/sys/windows"
)

type setupPaths struct {
	Transfer string `json:"transfer"`
	VM       string `json:"vm"`
	Profile  string `json:"profile"`
}

// app comes only from cage.CustomApplicationDirectory. Never use an inherited
// profile to decide where an installer is allowed to create or inspect files.
func setupPathsCommand(app, configured string, args []string, out io.Writer) error {
	if app == "" {
		return errors.New("仅支持带有 resources\\custom-profile 标记的定制安装包")
	}
	profile := filepath.Join(app, "Profile")
	if configured != "" && !paths.Equal(filepath.Clean(configured), filepath.Join(profile, "config.json")) {
		return errors.New("CLAUDE_CAGE_CONFIG 指向了其他配置，无法使用本次安装的独立资料目录")
	}
	if err := validateSetupDirectory(profile); err != nil {
		return fmt.Errorf("资料目录不可用：%w", err)
	}
	var requested setupPaths
	switch {
	case len(args) == 3 && args[0] == "init":
		requested = setupPaths{Transfer: filepath.Clean(args[1]), VM: filepath.Clean(args[2]), Profile: profile}
		if err := requested.initialize(); err != nil {
			return err
		}
	case len(args) == 1 && args[0] == "check":
	default:
		return errors.New("用法：setup-paths init <文件传输根目录> <虚拟机目录> 或 setup-paths check")
	}
	confirmed, err := readSetupPaths(profile)
	if err != nil {
		return err
	}
	if requested.Profile != "" && (!paths.Equal(requested.Transfer, confirmed.Transfer) || !paths.Equal(requested.VM, confirmed.VM)) {
		return errors.New("安装后的实际目录与所选目录不一致，请保留现场并检查")
	}
	return json.NewEncoder(out).Encode(confirmed)
}

func validateSetupDirectory(dir string) error {
	volume := filepath.VolumeName(dir)
	if !filepath.IsAbs(dir) || len(volume) != 2 || filepath.Dir(dir) == dir || !filepath.IsLocal(dir[3:]) {
		return errors.New("请选择本地磁盘上的绝对路径，不能使用根目录、网络路径或设备名")
	}
	for _, name := range strings.Split(dir[3:], "\\") {
		if strings.TrimRight(name, " .") != name || strings.ContainsAny(name, ":<>\"|?*") {
			return errors.New("目录名包含无效字符或以空格、句点结尾")
		}
	}
	root, err := windows.UTF16PtrFromString(volume + "\\")
	if err != nil {
		return err
	}
	if kind := windows.GetDriveType(root); kind != windows.DRIVE_FIXED && kind != windows.DRIVE_REMOVABLE {
		return errors.New("请使用已连接的本地磁盘")
	}
	actual, err := cage.StoragePhysicalPath(dir)
	if err != nil {
		return err
	}
	if !paths.Equal(actual, dir) {
		return errors.New("目录包含链接或别名，请直接选择真实位置")
	}
	return nil
}

func (p setupPaths) validate() error {
	if err := validateSetupDirectory(p.Transfer); err != nil {
		return fmt.Errorf("文件传输目录不可用：%w", err)
	}
	if err := validateSetupDirectory(p.VM); err != nil {
		return fmt.Errorf("虚拟机目录不可用：%w", err)
	}
	app := filepath.Dir(p.Profile)
	if cage.StoragePathsOverlap(p.Transfer, p.VM) || cage.StoragePathsOverlap(app, p.Transfer) || cage.StoragePathsOverlap(app, p.VM) {
		return errors.New("安装、文件传输和虚拟机目录必须分开，不能互相包含")
	}
	if _, invalid := mounts.Unmountable(paths.Host(p.Transfer)); invalid {
		return errors.New("文件传输目录无法共享到虚拟机，请移除空白字符、控制字符或连续的两个左花括号")
	}
	return nil
}

func (p setupPaths) initialize() error {
	if err := p.validate(); err != nil {
		return err
	}
	for _, dir := range []string{p.Profile, p.Transfer, p.VM} {
		if _, err := os.Lstat(dir); err == nil {
			return fmt.Errorf("仅支持全新安装，目录已经存在：%s", dir)
		} else if !os.IsNotExist(err) {
			return err
		}
	}
	if err := cage.ValidateProfileLimaSocketPaths(p.Profile); err != nil {
		return err
	}
	if err := cage.ValidateStorageTarget(p.Profile, p.VM); err != nil {
		return err
	}
	// Exclusively claim each leaf before setting ACLs. Never adopt an existing
	// empty directory, migrate another profile, or delete a partially used VM.
	if err := os.Mkdir(p.Profile, 0700); err != nil {
		return err
	}
	if err := host.EnsurePrivateDir(p.Profile); err != nil {
		return fmt.Errorf("无法保护资料目录：%w", err)
	}
	if err := workbench.InitializeTransfer(p.Profile, p.Transfer); err != nil {
		return fmt.Errorf("初始化文件传输目录失败：%w", err)
	}
	current, err := cage.GetStorageLocation(p.Profile)
	if err != nil {
		return err
	}
	if current.Custom || current.HasEnvironment || !paths.Equal(current.Directory, filepath.Join(p.Profile, "state")) {
		return errors.New("资料目录中已存在环境，已停止安装")
	}
	if _, err := os.Lstat(current.Directory); !os.IsNotExist(err) {
		return errors.New("虚拟机目录已被占用，已停止安装")
	}
	if err := os.MkdirAll(filepath.Dir(p.VM), 0700); err != nil {
		return err
	}
	if err := os.Mkdir(p.VM, 0700); err != nil {
		return err
	}
	_, err = cage.MoveStorage(context.Background(), p.Profile, p.VM, current, nil)
	return err
}

func readSetupPaths(profile string) (setupPaths, error) {
	var result setupPaths
	// GetStorageLocation normally creates a missing lock or recovers an
	// interrupted move. Hold an existing shared lease and refuse recovery so
	// setup-paths check cannot change the profile it was asked to verify.
	lockPath := filepath.Join(profile, "environment-storage.lock")
	if info, err := os.Lstat(lockPath); err != nil || !info.Mode().IsRegular() {
		return result, errors.New("未找到有效的环境存储锁，请核对安装目录")
	}
	lock, err := os.Open(lockPath)
	if err != nil {
		return result, err
	}
	defer lock.Close()
	if err := windows.LockFileEx(windows.Handle(lock.Fd()), windows.LOCKFILE_FAIL_IMMEDIATELY, 0, 1, 0, new(windows.Overlapped)); err != nil {
		return result, errors.New("环境正在迁移或存储锁不可用，请稍后再检查")
	}
	if _, err := os.Lstat(filepath.Join(profile, "environment-storage-pending.json")); !os.IsNotExist(err) {
		return result, errors.New("环境存储迁移未完成，请先在应用中恢复")
	}
	location, err := cage.GetStorageLocation(profile)
	if err != nil {
		return result, err
	}
	if !location.Custom || location.Missing {
		return result, errors.New("未找到有效的独立虚拟机目录绑定")
	}
	transfer, err := workbench.CheckTransfer(profile)
	if err != nil {
		return result, fmt.Errorf("核对文件传输目录失败：%w", err)
	}
	if err := cage.ValidateProfileLimaSocketPaths(profile); err != nil {
		return result, err
	}
	result = setupPaths{Transfer: transfer, VM: location.Directory, Profile: profile}
	return result, result.validate()
}
