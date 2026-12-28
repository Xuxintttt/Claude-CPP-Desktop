# Claude C++ Desktop

这里收录三个独立构建的桌面项目。Claude C++ 是项目名称，工程使用 Go、Swift、C、C# 和 Web 前端等多种语言。

| 目录 | 版本 | 主要内容 |
| --- | --- | --- |
| [windows](windows/) | 0.2.5-custom.7 | Windows 桌面定制、安装向导、虚拟机与文件位置选项 |
| [mac-illustrated](mac-illustrated/) | 0.2.8 | Apple 芯片 Mac 插画界面和原生外壳 |
| [mac-native](mac-native/) | 1.0.0 | 早期 macOS 菜单栏启动器、受管会话与网络组件 |

## 开始阅读

Windows 版的后端和前端从 [构建脚本](windows/scripts/build-custom-windows.ps1) 进入。面向 custom.7 的安装器在 [custom-setup](windows/packaging/windows/custom-setup/)。Apple 芯片版的组装入口为 [illustrated-mac.sh](mac-illustrated/scripts/illustrated-mac.sh)，要求自行准备经过校验的兼容运行时。早期原生版见 [mac-native 说明](mac-native/README.md)。

后续以 Claude C++ 命名的双机网络控制器单独保存在 [MiniGate Dual Host](https://github.com/Xuxintttt/MiniGate-Dual-Host)。打开不同目录前请先核对目标平台及版本。目录内的上游使用说明和旧发行说明仅供追溯。

## 来源及发布范围

桌面定制源自 [Claude Cage](https://github.com/Lee-xeo/Claude-Cage)。请保留各子目录中的 LICENSE、NOTICE 和第三方声明。Windows 的 [Mihomo](windows/components/mihomo/) 组件独立适用 GPL-3.0。发布内容不含官方客户端、安装包、虚拟机磁盘、配对资料和运行日志。已排除含示例私钥的第三方测试文件和配套证书，完整上游测试需要补齐相应测试夹具。

各目录的版本代表源码来源。未对公开整理后的完整源码重新做各平台的构建及联机验收。

补充的离线验证程序及所需条件见 [qa-extras](qa-extras/README.md)。
