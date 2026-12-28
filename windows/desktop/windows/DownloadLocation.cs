using System;
using System.IO;
using System.Text;
using System.Windows.Forms;

namespace Cage.Windows
{
    // The same code is compiled into the setup application and the native shell.
    internal static class DownloadLocation
    {
        public const string FileName = "download-save-folder.txt";

        public static void Install(string profile, string path)
        {
            Validate(path);
            using (var file = new FileStream(Path.Combine(profile, FileName), FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (var text = new StreamWriter(file, new UTF8Encoding(false)))
                text.Write(path);
            using (var picker = new SaveFileDialog())
            {
                Apply(picker, profile);
                if (!string.Equals(picker.InitialDirectory, path, StringComparison.OrdinalIgnoreCase))
                    throw new IOException("无法核对另存为目录。");
            }
        }

        private static void Validate(string path)
        {
            if (path.Length < 4 || !char.IsLetter(path[0]) || path[1] != ':' || path[2] != '\\' ||
                path.IndexOfAny(Path.GetInvalidPathChars()) >= 0 || path.Substring(2).Contains(":") ||
                !string.Equals(path, Path.GetFullPath(path), StringComparison.OrdinalIgnoreCase) ||
                !Directory.Exists(path))
                throw new IOException("默认保存目录不可用，请检查磁盘连接和文件夹位置。");
        }

        public static void Apply(SaveFileDialog picker, string profile)
        {
            var record = Path.Combine(profile, FileName);
            if (!File.Exists(record) && !File.Exists(Path.Combine(profile, "installed-transfer.json"))) return;
            var path = File.ReadAllText(record, new UTF8Encoding(false, true));
            Validate(path);
            picker.InitialDirectory = path;
            picker.RestoreDirectory = true;
        }
    }
}
