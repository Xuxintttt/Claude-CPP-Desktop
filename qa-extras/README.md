# Claude C++ 补充测试

这里保存了桌面插画版与 Windows 安装向导的独立验收工具。脚本只按需启动，仓库不含浏览器缓存、已安装客户端、个人工作区、生成的界面图片或安装包。

## 插画版界面

在 `mac-illustrated` 按构建说明准备 UI、Playwright 和本地 Chromium。回到仓库根目录后运行 `node qa-extras/edition-qa.mjs light 1280 832`。深色模式可运行 `node qa-extras/edition-qa.mjs night 1280 832 dark`。

脚本在回环地址提供已构建的界面，使用工作台模拟数据，检查图册切换、布局、设置与登录界面。截图和 JSON 报告写入每次新建的临时目录，路径会打印到终端。

## Windows 安装向导

在支持 WPF 的 Windows PowerShell 环境中使用 STA 模式。仅指定自己构建并核验过的安装程序。这两个工具会加载安装程序的代码。

| 脚本 | 参数和预期行为 |
|---|---|
| windows/TestSetup.ps1 | 传入 `-Exe` 和新的绝对路径 `-Output` 可检查界面与驱动器选择。如果同时传入 `-AppRoot` 和 `-FilesRoot`，还会在新的本地测试目录执行安装，验证目录限制及模拟桌面快捷方式。 |
| windows/TestWizard.ps1 | 传入 `-Exe` 和新的绝对路径 `-Root`。会触发真正的向导安装，核对完成页面和四个测试目录。 |

为安装测试准备足够的可用空间。测试完成后保留文件供核对。不要将现有安装目录、个人资料或网络共享目录用作测试目标。
