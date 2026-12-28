package workbench

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"github.com/Lee-xeo/Claude-Cage/internal/cage"
	"github.com/Lee-xeo/Claude-Cage/internal/host"
	"github.com/Lee-xeo/Claude-Cage/internal/paths"
)

// The pin belongs in the private profile. Files on the share itself can be
// changed by the guest and cannot establish ownership of a host directory.
const installedTransferFile = "installed-transfer.json"

type transferPin struct {
	Directory   string `json:"directory"`
	RootID      string `json:"root_id"`
	DownloadsID string `json:"downloads_id"`
}

func inspectTransfer(profile, directory string) (transferPin, error) {
	real, err := validateWorkspace(directory, profile)
	if err != nil {
		return transferPin{}, err
	}
	if !paths.Equal(real, directory) {
		return transferPin{}, errors.New("下载暂存目录不能经过目录链接")
	}
	if err = mountableEnvironmentDir(real); err != nil {
		return transferPin{}, err
	}
	pin := transferPin{Directory: real}
	if pin.RootID, err = transferDirectoryID(real); err != nil {
		return transferPin{}, err
	}
	pin.DownloadsID, err = transferDirectoryID(filepath.Join(real, "Downloads"))
	return pin, err
}

// InitializeTransfer is for a new profile only. Never adopt an existing
// directory (even an empty one) or turn a previous project into a VM share.
func InitializeTransfer(profile, transfer string) (err error) {
	if !filepath.IsAbs(profile) || !filepath.IsAbs(transfer) || filepath.Clean(transfer) != transfer ||
		filepath.Dir(transfer) == transfer || cage.StoragePathsOverlap(profile, transfer) {
		return errors.New("下载暂存需要独立的本地绝对路径，不能使用盘符根目录或配置目录")
	}
	if _, err = transferDirectoryID(profile); err != nil {
		return fmt.Errorf("安装配置目录无效：%w", err)
	}
	envPath := filepath.Join(profile, "environment.json")
	pinPath := filepath.Join(profile, installedTransferFile)
	for _, path := range []string{envPath, pinPath, transfer} {
		if _, e := os.Lstat(path); !errors.Is(e, os.ErrNotExist) {
			return fmt.Errorf("下载暂存目录或配置已存在或不可访问，请另选新目录：%s", path)
		}
	}
	if err = mountableEnvironmentDir(transfer); err != nil {
		return err
	}
	real, err := cage.StoragePhysicalPath(transfer)
	if err != nil || !paths.Equal(transfer, real) {
		return errors.New("下载暂存路径不可用或包含目录链接，请选择真实目录")
	}
	if err = os.MkdirAll(filepath.Dir(transfer), 0700); err != nil {
		return err
	}
	if err = os.Mkdir(transfer, 0700); err != nil {
		return err
	}
	defer func() {
		if err != nil {
			_ = os.Remove(transfer) // Empty directories only, never recursive.
		}
	}()
	if err = host.EnsurePrivateDir(transfer); err != nil {
		return err
	}
	downloads := filepath.Join(transfer, "Downloads")
	if err = os.Mkdir(downloads, 0700); err != nil {
		return err
	}
	defer func() {
		if err != nil {
			_ = os.Remove(downloads)
		}
	}()
	pin, err := inspectTransfer(profile, transfer)
	if err != nil {
		return err
	}
	encoded, err := json.Marshal(pin)
	if err != nil {
		return err
	}
	if err = host.CreatePrivateFile(pinPath, encoded); err != nil {
		return err
	}
	defer func() {
		if err != nil {
			_ = os.Remove(pinPath)
		}
	}()
	encoded, err = json.Marshal(cage.EnvironmentRecord{Directory: pin.Directory, DedicatedTransfer: true})
	if err != nil {
		return err
	}
	if err = host.CreatePrivateFile(envPath, encoded); err != nil {
		return err
	}
	if _, err = CheckTransfer(profile); err != nil {
		_ = os.Remove(envPath)
	}
	return err
}

func verifiedEnvironmentRecord(profile string) (cage.EnvironmentRecord, error) {
	record, err := cage.LoadEnvironmentRecord(profile)
	if err != nil {
		return record, err
	}
	pinPath := filepath.Join(profile, installedTransferFile)
	if !record.DedicatedTransfer {
		if _, err := os.Lstat(pinPath); errors.Is(err, os.ErrNotExist) {
			return record, nil // Legacy profiles keep their previous behavior.
		}
		return record, errors.New("安装时的下载暂存配置不完整，请恢复原配置")
	}
	for _, path := range []string{pinPath, filepath.Join(profile, "environment.json")} {
		if err := host.CheckPrivateFile(path); err != nil {
			return record, fmt.Errorf("无法确认下载暂存配置：%w", err)
		}
	}
	var pin transferPin
	data, err := os.ReadFile(pinPath)
	if err != nil || json.Unmarshal(data, &pin) != nil || pin.Directory != record.Directory || record.IdentityDirectory != "" {
		return record, errors.New("下载暂存位置与安装记录不一致，请恢复原配置")
	}
	actual, err := inspectTransfer(profile, record.Directory)
	if err != nil {
		return record, fmt.Errorf("请检查下载暂存目录 %s 和 Downloads 子目录：%w", record.Directory, err)
	}
	if actual != pin {
		return record, errors.New("下载暂存目录或 Downloads 子目录已被替换，请恢复原目录后再启动")
	}
	return record, nil
}

// CheckTransfer returns the verified host share, whose Downloads subfolder
// receives automatic browser and desktop downloads.
func CheckTransfer(profile string) (string, error) {
	record, err := verifiedEnvironmentRecord(profile)
	if err != nil {
		return "", err
	}
	if !record.DedicatedTransfer {
		return "", errors.New("此配置没有安装时指定的下载暂存目录")
	}
	return record.Directory, nil
}
