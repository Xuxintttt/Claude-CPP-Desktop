using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Forms = System.Windows.Forms;

internal sealed class Wizard
{
    public readonly Window View;
    readonly TextBox[] fields = new TextBox[4];
    readonly ComboBox drive;
    readonly Button next, cancel;
    readonly CheckBox shortcut;
    Locations installed;
    bool busy;
    T UI<T>(string name) where T : FrameworkElement => (T)View.FindName(name);
    void Show(string name, bool show) => UI<FrameworkElement>(name).Visibility = show ? Visibility.Visible : Visibility.Collapsed;
    void Label(string name, string text) => UI<TextBlock>(name).Text = text;

    public Wizard()
    {
        using (var xml = Setup.Resource("Window.xaml")) View = (Window)XamlReader.Load(xml);
        var logo = new BitmapImage();
        using (var png = Setup.Resource("logo.png"))
        {
            logo.BeginInit(); logo.CacheOption = BitmapCacheOption.OnLoad; logo.StreamSource = png; logo.EndInit();
        }
        View.Icon = logo;
        UI<Image>("Logo").Source = logo;
        View.MaxHeight = Math.Max(360, SystemParameters.WorkArea.Height - 16);
        View.Width = Math.Min(View.Width, SystemParameters.WorkArea.Width - 12);
        Label("Version", Info.Version + "    ·    Windows x64");
        Label("SizeHint", "程序约占 " + Math.Ceiling(Info.Bytes / 1048576d) + " MiB，独立配置保存在 Profile 中");
        drive = UI<ComboBox>("Drive");
        next = UI<Button>("Next");
        cancel = UI<Button>("Cancel");
        shortcut = UI<CheckBox>("Shortcut");
        for (int i = 0; i < fields.Length; ++i)
        {
            int index = i;
            fields[i] = UI<TextBox>("Path" + i);
            UI<Button>("Browse" + i).Click += (_, __) => Browse(index);
        }
        foreach (var disk in DriveInfo.GetDrives())
        {
            try
            {
                if (disk.DriveType != DriveType.Fixed || !disk.IsReady || !Locations.Equal(disk.DriveFormat, "NTFS")) continue;
                drive.Items.Add(new ComboBoxItem { Content = disk.Name.Substring(0,2) + "   可用 " + (disk.AvailableFreeSpace / 1073741824d).ToString("0.#") + " GiB", Tag = disk.Name });
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        drive.SelectionChanged += (_, __) => {
            if (drive.SelectedItem is ComboBoxItem disk) SetDisk((string)disk.Tag);
        };
        drive.SelectedItem = drive.Items.Cast<ComboBoxItem>().FirstOrDefault(d => (string)d.Tag == @"D:\")
            ?? drive.Items.Cast<ComboBoxItem>().FirstOrDefault();
        next.Click += async (_, __) => await Submit();
        cancel.Click += (_, __) => View.Close();
        View.Closing += (_, e) => e.Cancel = busy;
    }

    void SetDisk(string root)
    {
        string parent = root;
        string user = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (Locations.Equal(Path.GetPathRoot(user), root) && !user.Any(char.IsWhiteSpace) &&
            System.Text.Encoding.UTF8.GetByteCount(user) <= 32) parent = user;
        string folder = Path.Combine(parent, "ClaudeCpp");
        for (int n = 2; n <= 999 && (Directory.Exists(folder) || File.Exists(folder)); ++n)
            folder = Path.Combine(parent, "ClaudeCpp-" + n);
        for (int i = 0; i < 4; ++i) fields[i].Text = Path.Combine(folder, Locations.Leaves[i]);
    }

    private sealed class Owner : Forms.IWin32Window
    {
        public IntPtr Handle { get; }
        public Owner(Window window) { Handle = new WindowInteropHelper(window).Handle; }
    }
    void Browse(int index)
    {
        using (var picker = new Forms.FolderBrowserDialog())
        {
            picker.Description = index == 2 ? "请选择下载时“另存为”的默认文件夹。" :
                "请选择存放位置。安装程序会在其中新建 " + Locations.Leaves[index] + " 文件夹，名称可在主界面修改。";
            var current = fields[index].Text;
            try
            {
                current = Locations.Normalize(current);
                while (!Directory.Exists(current) && current.Length > 3) current = Path.GetDirectoryName(current);
                if (Directory.Exists(current)) picker.SelectedPath = current;
            }
            catch (Exception) { }
            if (picker.ShowDialog(new Owner(View)) == Forms.DialogResult.OK)
                fields[index].Text = index == 2 ? picker.SelectedPath : Path.Combine(picker.SelectedPath, Locations.Leaves[index]);
        }
    }

    void Progress(int value, string message)
    {
        UI<ProgressBar>("Meter").Value = value;
        Label("Percent", value + "%");
        Label("Status", message);
    }

    void SetBusy(bool active)
    {
        busy = active;
        next.IsEnabled = cancel.IsEnabled = !active;
        foreach (string name in new[] { "Volume", "Paths", "Shortcut", "Note" }) Show(name, !active);
        Show("Progress", active);
        next.Content = active ? "正在安装…" : "开始安装";
        Label("TitleText", active ? "正在安装 Claude C++" : "选择安装位置");
        Label("Description", active ? "安装期间请保持所选磁盘连接。" : "选择磁盘可一次设置四处位置，也可以单独修改下方路径。");
        UI<ScrollViewer>("Body").ScrollToTop();
    }

    void Complete(Locations loc, string link)
    {
        installed = loc;
        busy = false;
        next.IsEnabled = cancel.IsEnabled = true;
        Show("Progress", false);
        Show("Finish", true);
        Label("TitleText", "安装完成");
        Label("Description", "四处位置已核对。首次打开后，请设置网络并确认系统与存储。");
        var rows = UI<StackPanel>("Finish");
        string[] values = { loc.App, loc.Downloads, loc.Save, loc.VM };
        for (int i = 0; i < values.Length; ++i)
        {
            var row = new DockPanel { Margin = new Thickness(0, 4, 0, 6) };
            row.Children.Add(new TextBlock { Text = Locations.Names[i], Width = 85, Foreground = Brushes.DimGray });
            row.Children.Add(new TextBlock { Text = values[i], TextWrapping = TextWrapping.Wrap });
            rows.Children.Add(row);
        }
        if (link != "") rows.Children.Add(new TextBlock { Text = link, Margin = new Thickness(0,14,0,0), TextWrapping = TextWrapping.Wrap });
        next.Content = "打开 Claude C++";
        cancel.Content = "完成";
        if (!Setup.WebViewPresent())
        {
            Label("NoteText", "本机缺少 WebView2。请先安装随附的微软运行组件，完成后再打开程序。");
            Show("Note", true);
            next.Content = "安装 WebView2";
        }
    }

    async Task Submit()
    {
        if (busy) return;
        try
        {
            if (installed != null)
            {
                if (!Setup.WebViewPresent())
                {
                    Setup.Verify(installed.WebView, Info.WebView);
                    next.IsEnabled = false;
                    next.Content = "等待组件安装…";
                    try
                    {
                        using (var runtime = Process.Start(new ProcessStartInfo(installed.WebView) { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(installed.WebView) }))
                            if (runtime != null) await Task.Run(() => runtime.WaitForExit());
                    }
                    finally
                    {
                        bool ready = Setup.WebViewPresent();
                        Show("Note", !ready);
                        next.Content = ready ? "打开 Claude C++" : "安装 WebView2";
                        next.IsEnabled = true;
                    }
                    return;
                }
                Setup.Verify(installed.Launcher, Info.Launcher);
                Process.Start(new ProcessStartInfo(installed.Launcher) { UseShellExecute = false, WorkingDirectory = installed.App });
                View.Close();
                return;
            }
            var loc = new Locations(fields.Select(f => f.Text).ToArray());
            SetBusy(true);
            await Task.Run(() => Setup.Install(loc, (n, text) => View.Dispatcher.Invoke(() => Progress(n, text))));
            string link = "";
            if (shortcut.IsChecked == true)
            {
                try { link = "已创建桌面快捷方式 “" + Setup.Shortcut(loc, Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)) + "”。"; }
                catch (Exception) { link = "未能创建桌面快捷方式。请从程序安装目录打开 Claude C++.exe。"; }
            }
            Complete(loc, link);
        }
        catch (Exception error)
        {
            if (installed == null) SetBusy(false);
            MessageBox.Show(View, error.Message, installed == null ? "请检查安装位置" : "无法启动", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    [STAThread]
    public static int Main()
    {
        try
        {
            if (Environment.OSVersion.Version.Build < 19045 ||
                string.Equals(Environment.GetEnvironmentVariable("PROCESSOR_ARCHITEW6432"), "ARM64", StringComparison.OrdinalIgnoreCase))
                throw new PlatformNotSupportedException("需要 Windows 10 22H2 或 Windows 11 x64 系统。");
            return new Application().Run(new Wizard().View);
        }
        catch (Exception error)
        {
            MessageBox.Show(error.GetBaseException().Message, "Claude C++ 安装程序", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }
}
