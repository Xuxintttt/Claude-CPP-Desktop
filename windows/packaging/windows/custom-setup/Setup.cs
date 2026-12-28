using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using Cage.Windows;

[assembly: AssemblyTitle("Claude C++ 安装程序")]
[assembly: AssemblyProduct("Claude C++")]
[assembly: AssemblyDescription("Windows x64 简易安装版")]
[assembly: AssemblyVersion("0.2.5.7")]
[assembly: AssemblyInformationalVersion(Info.Version)]

internal sealed class Locations
{
    public readonly string App, Transfer, Save, VM;
    public string Profile => Path.Combine(App, "Profile");
    public string Downloads => Path.Combine(Transfer, "Downloads");
    public string Launcher => Path.Combine(App, "Claude C++.exe");
    public string Backend => Path.Combine(App, @"resources\cage.exe");
    public string WebView => Path.Combine(App, @"resources\runtime\MicrosoftEdgeWebView2RuntimeInstallerX64.exe");
    public static readonly string[] Leaves = { "App", "Transfer", "Files", "VM" };
    public static readonly string[] Names = { "程序安装", "自动下载", "默认保存", "虚拟机" };

    public static bool Equal(string p, string q) => string.Equals(p, q, StringComparison.OrdinalIgnoreCase);
    public static bool Under(string p, string parent) =>
        !string.IsNullOrEmpty(parent) && (Equal(p, parent) || p.StartsWith(parent.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase));

    public static string Normalize(string raw)
    {
        var path = raw.Trim().Replace('/', '\\').TrimEnd('\\');
        if (!Regex.IsMatch(path, @"^[a-zA-Z]:\\[^\\]")) throw new IOException("请输入本地磁盘上的完整文件夹路径。");
        foreach (var part in path.Substring(3).Split('\\'))
            if (part.Length == 0 || part.EndsWith(".") || part.EndsWith(" ") ||
                part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
                Regex.IsMatch(part, @"^(CON|PRN|AUX|NUL|CLOCK\$|COM[0-9¹²³]|LPT[0-9¹²³])\s*(\.|$)", RegexOptions.IgnoreCase))
                throw new IOException("文件夹名含无效字符、相对路径或 Windows 保留名称。");
        if (path.Length > 210 || !Equal(Path.GetFullPath(path), path)) throw new IOException("请直接填写较短的实际路径。");
        return char.ToUpperInvariant(path[0]) + path.Substring(1);
    }

    public static void CheckParents(string path)
    {
        for (var item = new DirectoryInfo(path); item != null; item = item.Parent)
        {
            FileAttributes attrs;
            try { attrs = File.GetAttributes(item.FullName); }
            catch (FileNotFoundException) { continue; }
            catch (DirectoryNotFoundException) { continue; }
            if ((attrs & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != FileAttributes.Directory)
                throw new IOException("请避开文件、联接和链接目录。\n" + item.FullName);
            if (File.Exists(Path.Combine(item.FullName, ".cage-storage-id")) ||
                File.Exists(Path.Combine(item.FullName, "installed-transfer.json")) ||
                File.Exists(Path.Combine(item.FullName, "environment-storage.json")) ||
                File.Exists(Path.Combine(item.FullName, "resources", "custom-profile")))
                throw new IOException("请选择已有应用和虚拟机以外的文件夹。\n" + item.FullName);
        }
    }

    public Locations(string[] input)
    {
        var paths = new string[4];
        for (int i = 0; i < 4; ++i)
        {
            try
            {
                string path = paths[i] = Normalize(input[i]);
                var disk = new DriveInfo(Path.GetPathRoot(path));
                if (!disk.IsReady || disk.DriveType != DriveType.Fixed)
                    throw new IOException("请选择已连接的本机固定磁盘。");
                if (i != 2 && !Equal(disk.DriveFormat, "NTFS"))
                    throw new IOException("程序、传输和虚拟机目录请放在 NTFS 分区。");
                if (i == 0 && disk.AvailableFreeSpace < Info.Bytes + 32L * 1024 * 1024)
                    throw new IOException("程序磁盘的可用空间不足。请至少留出 " + (Info.Bytes / 1048576 + 33) + " MB。");
                if (i != 2 && Directory.Exists(path))
                    throw new IOException("目录已存在。为保护原文件，请使用一个尚未创建的新目录。\n" + path);
                if (i == 1 && (path.Any(char.IsWhiteSpace) || path.Contains("{{")))
                    throw new IOException("传输路径不能包含空格、空白字符或连续两个左花括号。");
                if (i == 0 && Encoding.UTF8.GetByteCount(path + @"\Profile\state\lima\base-building\ssh.sock.1234567890123456") > 107)
                    throw new IOException(@"路径太长，虚拟机无法连接。请使用较短的目录，例如 D:\ClaudeCpp\App。");
                if (i != 2 && (Under(path, Path.GetTempPath()) || Under(path, Environment.GetFolderPath(Environment.SpecialFolder.Windows)) ||
                    Under(path, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "AppData"))))
                    throw new IOException("请使用 Windows、AppData 和临时目录以外的位置。");
                CheckParents(path);
                for (int j = 0; j < i; ++j)
                    if (Under(path, paths[j]) || Under(paths[j], path))
                        throw new IOException("不能与“" + Names[j] + "”相同或互相包含。");
            }
            catch (Exception e) { throw new IOException("“" + Names[i] + "”位置不可用。\n" + e.Message, e); }
        }
        App = paths[0]; Transfer = paths[1]; Save = paths[2]; VM = paths[3];
        if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("CLAUDE_CAGE_CONFIG")))
            throw new IOException("当前启动环境设置了 CLAUDE_CAGE_CONFIG，可能会使用另一套资料。请在没有此覆盖设置的环境中安装。");
    }
}

internal static class Setup
{
    public static Stream Resource(string name) => typeof(Setup).Assembly.GetManifestResourceStream(name) ?? throw new IOException("缺少安装资源 " + name);
    private static string Hex(byte[] data) => BitConverter.ToString(data).Replace("-", "").ToLowerInvariant();
    private static string Digest(Stream stream) { using (var sha = SHA256.Create()) return Hex(sha.ComputeHash(stream)); }
    private static string Key(string target)
    {
        using (var algorithm = SHA256.Create())
            return Hex(algorithm.ComputeHash(Encoding.UTF8.GetBytes(target.ToUpperInvariant()))).ToUpperInvariant();
    }
    public static void Verify(string path, string expected)
    {
        using (var file = File.OpenRead(path))
            if (Digest(file) != expected) throw new IOException("文件校验失败，请重新获取安装包。\n" + path);
    }
    public static bool WebViewPresent()
    {
        const string id = @"\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}";
        foreach (string root in new[] { @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node", @"HKEY_LOCAL_MACHINE\SOFTWARE", @"HKEY_CURRENT_USER\Software" })
        {
            var value = Registry.GetValue(root + id, "pv", null) as string;
            if (Version.TryParse(value, out var v) && v.Major > 0) return true;
        }
        return false;
    }
    static void ReadBack(Locations loc, bool initialize)
    {
        var args = initialize ? "setup-paths init \"" + loc.Transfer + "\" \"" + loc.VM + "\"" : "setup-paths check";
        var start = new ProcessStartInfo(loc.Backend, args) {
            WorkingDirectory = loc.App, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
        };
        using (var proc = Process.Start(start))
        {
            var stdout = proc.StandardOutput.ReadToEndAsync();
            var stderr = proc.StandardError.ReadToEndAsync();
            if (!proc.WaitForExit(90000)) throw new IOException("等待目录登记超时。请先检查已生成的目录。");
            if (proc.ExitCode != 0) throw new IOException(stderr.Result.Trim().Length > 0 ? stderr.Result.Trim() : "目录登记未完成。");
            var state = new JavaScriptSerializer().Deserialize<Dictionary<string, string>>(stdout.Result);
            if (!Locations.Equal(state["transfer"], loc.Transfer) || !Locations.Equal(state["vm"], loc.VM) || !Locations.Equal(state["profile"], loc.Profile))
                throw new IOException("回读的目录与选择不一致，已停止安装。");
        }
    }

    static void Unpack(string stage, Action<int,string> status, List<string> createdFiles, HashSet<string> createdDirs)
    {
        using (Stream stream = Resource("payload.zip"))
        {
            status(3, "正在校验安装包…");
            if (Digest(stream) != Info.Payload) throw new InvalidDataException("安装包校验失败，请重新获取完整文件。");
            stream.Position = 0;
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                long unpacked = 0;
                int last = 0;
                byte[] buffer = new byte[262144];
                foreach (var item in archive.Entries)
                {
                    var rel = item.FullName.Replace('/', '\\');
                    if (string.IsNullOrEmpty(item.Name) || Path.IsPathRooted(rel) || rel.Contains(":") || rel.Split('\\').Any(p => p == "." || p == ".." || p == ""))
                        throw new IOException("安装包包含无效文件名。");
                    var file = Path.GetFullPath(Path.Combine(stage, rel));
                    if (!Locations.Under(file, stage)) throw new IOException("安装文件超出目标目录。");
                    var parent = Path.GetDirectoryName(file);
                    if (createdDirs.Add(parent))
                    {
                        Directory.CreateDirectory(parent);
                        for (string p = Path.GetDirectoryName(parent); !Locations.Equal(p, stage) && Locations.Under(p, stage); p = Path.GetDirectoryName(p))
                            createdDirs.Add(p);
                    }
                    using (var input = item.Open())
                    using (var output = new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    {
                        createdFiles.Add(file);
                        int n;
                        while ((n = input.Read(buffer, 0, buffer.Length)) != 0)
                        {
                            output.Write(buffer, 0, n);
                            unpacked += n;
                            int progress = (int)(unpacked * 77 / Info.Bytes) + 9;
                            if (progress != last) { status(progress, "正在安装程序与运行组件…"); last = progress; }
                        }
                        if (output.Length != item.Length) throw new IOException("文件解压不完整。\n" + item.Name);
                    }
                }
                if (unpacked != Info.Bytes) throw new IOException("安装文件大小不符。");
            }
        }
    }

    static void Probe(string folder)
    {
        Directory.CreateDirectory(folder);
        Locations.CheckParents(folder);
        var test = Path.Combine(folder, ".cpp-" + Guid.NewGuid().ToString("N"));
        using (var file = new FileStream(test, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, FileOptions.DeleteOnClose))
            file.WriteByte(1);
    }

    public static void Install(Locations loc, Action<int,string> report)
    {
        var parent = Path.GetDirectoryName(loc.App);
        var staging = Path.Combine(parent, ".cpp-" + Guid.NewGuid().ToString("N"));
        var ownedFiles = new List<string>();
        var ownedDirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        using (var guard = new Mutex(true, @"Global\Cage.Installation-" + Key(loc.App), out bool first))
        {
            if (!first) throw new IOException("另一份安装程序正在使用这个位置。");
            report(1, "正在检查磁盘和写入权限…");
            foreach (var folder in new[] { parent, Path.GetDirectoryName(loc.Transfer), Path.GetDirectoryName(loc.VM), loc.Save }.Distinct(StringComparer.OrdinalIgnoreCase))
                Probe(folder);
            if (Directory.Exists(staging)) throw new IOException("临时目录已存在，请重试。");
            var permissions = new DirectorySecurity();
            permissions.SetAccessRuleProtection(true, false);
            foreach (var identity in new[] { WindowsIdentity.GetCurrent().User, new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null) })
                permissions.AddAccessRule(new FileSystemAccessRule(identity, FileSystemRights.FullControl,
                    InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
            Directory.CreateDirectory(staging, permissions);
            bool placed = false;
            try
            {
                Unpack(staging, report, ownedFiles, ownedDirs);
                report(88, "正在校验主程序和虚拟机组件…");
                Verify(Path.Combine(staging, @"resources\cage.exe"), Info.Backend);
                Verify(Path.Combine(staging, "Claude C++.exe"), Info.Launcher);
                foreach (string planned in new[] { loc.App, loc.Transfer, loc.VM })
                {
                    Locations.CheckParents(planned);
                    if (Directory.Exists(planned)) throw new IOException("目录已被占用，请重新选择。\n" + planned);
                }
                // Don't leave a launchable desktop shell with missing or partially written settings.
                var pending = Path.Combine(staging, "Claude C++.exe.pending");
                File.Move(Path.Combine(staging, "Claude C++.exe"), pending);
                ownedFiles.Add(pending);
                Directory.Move(staging, loc.App);
                placed = true;
                report(92, "正在登记下载目录和虚拟机存储…");
                ReadBack(loc, true);
                DownloadLocation.Install(loc.Profile, loc.Save);
                report(97, "正在重新读取并核对四处位置…");
                ReadBack(loc, false);
                File.Move(loc.Launcher + ".pending", loc.Launcher);
                report(100, "所有位置均已核对。");
            }
            catch (Exception error) when (placed)
            {
                throw new IOException(error.Message + "\n\n未完成安装。已保留生成的目录，请勿从中启动。重试时请选择新的安装、传输和虚拟机目录。", error);
            }
            finally
            {
                // Only files this process created in its unique staging area. Never recurse into a VM junction.
                if (!placed)
                {
                    foreach (string file in ownedFiles) try { File.Delete(file); } catch (IOException) { } catch (UnauthorizedAccessException) { }
                    foreach (string folder in ownedDirs.OrderByDescending(p => p.Length))
                        try { Directory.Delete(folder, false); } catch (IOException) { } catch (UnauthorizedAccessException) { }
                    try { Directory.Delete(staging, false); } catch (IOException) { } catch (UnauthorizedAccessException) { }
                }
            }
        }
    }

    public static string Shortcut(Locations loc, string desktop)
    {
        var shellType = Type.GetTypeFromProgID("WScript.Shell", true);
        dynamic shell = Activator.CreateInstance(shellType);
        var tmp = Path.Combine(desktop, ".cpp-" + Guid.NewGuid().ToString("N") + ".lnk");
        try
        {
            dynamic shortcut = shell.CreateShortcut(tmp);
            shortcut.TargetPath = loc.Launcher;
            shortcut.WorkingDirectory = loc.App;
            shortcut.IconLocation = loc.Launcher + ",0";
            shortcut.Description = "Claude C++ " + Info.Version;
            shortcut.Save();
            for (int n = 1; n <= 99; n++)
            {
                string name = n == 1 ? "Claude C++" : n == 2 ? "Claude C++ (custom.7)" : "Claude C++ (custom.7-" + n + ")";
                string link = Path.Combine(desktop, name + ".lnk");
                if (File.Exists(link) || Directory.Exists(link)) continue;
                File.Move(tmp, link);
                return name;
            }
            throw new IOException("同名快捷方式过多。");
        }
        finally { if (File.Exists(tmp)) File.Delete(tmp); }
    }
}
