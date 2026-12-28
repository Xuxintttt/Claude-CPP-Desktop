#if WINDOWS
using Cage.Windows;

internal static class DownloadLocationTests
{
    public static void Run()
    {
        var profile = Directory.CreateTempSubdirectory("cpp-download-").FullName;
        var destination = Directory.CreateDirectory(Path.Combine(profile, "本机 Files")).FullName;
        var saved = Path.Combine(profile, DownloadLocation.FileName);
        try
        {
            using var picker = new SaveFileDialog { FileName = "稿件.pdf" };
            DownloadLocation.Apply(picker, profile);
            if (picker.InitialDirectory != "") throw new Exception("Changed the legacy default");
            DownloadLocation.Install(profile, destination);
            for (int i = 0; i < 2; i++)
            {
                picker.InitialDirectory = Path.GetTempPath();
                DownloadLocation.Apply(picker, profile);
                if (picker.InitialDirectory != destination || picker.FileName != "稿件.pdf" || !picker.RestoreDirectory)
                    throw new Exception("Save As did not reload the installed folder");
            }
            Directory.Delete(destination);
            foreach (var invalid in new[] { destination, @"..\outside", @"\\server\share", @"C:\", "C:relative" })
            {
                File.WriteAllText(saved, invalid);
                try { DownloadLocation.Apply(picker, profile); }
                catch (IOException) { continue; }
                throw new Exception("Invalid folder accepted");
            }
        }
        finally
        {
            File.Delete(saved);
            if (Directory.Exists(destination)) Directory.Delete(destination);
            Directory.Delete(profile);
        }
        Console.WriteLine("PASS download Save As initialization, repeat selection, Unicode, missing/invalid folder, legacy defaults.");
    }
}
#endif
