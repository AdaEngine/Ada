using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

internal sealed class Setup
{
    private const string RegistryKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\AdaStudioStandalone";
    private static readonly Assembly Resources = typeof(Setup).Assembly;
    private readonly bool russian = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru";
    private readonly string work;
    private readonly string version;
    private readonly Window window;
    private readonly CancellationTokenSource cancellation = new CancellationTokenSource();
    private string destination;
    private bool working;
    private bool switching;
    private bool done;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr handle, int attribute, ref int value, int size);

    [STAThread]
    private static int Main()
    {
        string work = Path.Combine(Path.GetTempPath(), "ada-studio-setup-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(work);
            return new Application().Run(new Setup(work).window);
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Ada Studio Setup", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
        finally
        {
            if (Directory.Exists(work))
            {
                try { Directory.Delete(work, true); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }

    private Setup(string work)
    {
        this.work = work;
        using (var stream = Asset("version"))
        using (var reader = new StreamReader(stream))
            version = reader.ReadToEnd().Trim();

        foreach (string file in new[] {
            "OpenSans-Regular.ttf", "OpenSans-Semibold.ttf", "CalSans-Regular.ttf", "JetBrainsMono-Regular.ttf", "MaterialSymbolsRounded-Regular.ttf",
            "install_studio_windows.ps1", "Uninstall-AdaStudio.ps1"
        })
            WriteAsset(file);

        using (var stream = Asset("Setup.xaml"))
            window = (Window)XamlReader.Load(stream);
        window.MaxWidth = Math.Max(window.MinWidth, SystemParameters.WorkArea.Width);
        window.MaxHeight = Math.Max(window.MinHeight, SystemParameters.WorkArea.Height);
        window.Title = T("Ada Studio Setup", "Установщик Ada Studio");
        using (var icon = System.Drawing.Icon.ExtractAssociatedIcon(Resources.Location))
        {
            if (icon != null)
                window.Icon = System.Windows.Interop.Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
        }
        window.FontFamily = new FontFamily(new Uri(work + Path.DirectorySeparatorChar), "./#Open Sans");
        Get<TextBox>("Folder").FontFamily = new FontFamily(new Uri(work + Path.DirectorySeparatorChar), "./#JetBrains Mono");
        Get<TextBlock>("StatusIcon").FontFamily = new FontFamily(new Uri(work + Path.DirectorySeparatorChar), "./#Material Symbols Rounded");
        Get<Label>("PathLabel").Content = T("Installation folder", "Папка установки");
        Get<Button>("Browse").Content = T("Browse…", "Выбрать…");
        Get<Button>("Browse").Click += ChooseFolder;
        Get<Button>("Back").Click += delegate { window.Close(); };
        Get<Button>("Primary").Click += PrimaryClicked;
        window.Closing += delegate(object sender, System.ComponentModel.CancelEventArgs args)
        {
            if (!working) return;
            args.Cancel = true;
            if (switching) return;
            cancellation.Cancel();
            File.WriteAllText(Path.Combine(work, "cancel"), "");
            Get<Button>("Back").IsEnabled = false;
        };
        window.PreviewKeyDown += delegate(object sender, System.Windows.Input.KeyEventArgs args)
        {
            if (args.Key != System.Windows.Input.Key.Escape) return;
            args.Handled = true;
            window.Close();
        };
        var artwork = Bitmap("playground.png");
        Crop(artwork, "Planet", 116, 133, 300, 272);
        Crop(artwork, "Heart", 143, 866, 291, 252);
        Crop(artwork, "Flag", 899, 120, 269, 286);
        Crop(artwork, "Astronaut", 396, 342, 481, 595);
        Crop(artwork, "Star", 904, 873, 250, 254);
        ConfigureContrast();
        window.SourceInitialized += delegate { SetCaptionTheme(); };
        window.SizeChanged += delegate { AdaptLayout(); };
        window.Loaded += delegate { AdaptLayout(); Get<Button>("Primary").Focus(); };
        SystemParameters.StaticPropertyChanged += ContrastChanged;
        window.Closed += delegate { SystemParameters.StaticPropertyChanged -= ContrastChanged; };
        destination = DefaultDestination();
        ShowReady();
    }

    private string T(string english, string russianText) { return russian ? russianText : english; }
    private TElement Get<TElement>(string name) where TElement : class { return (TElement)window.FindName(name); }
    private static Stream Asset(string name) { return Resources.GetManifestResourceStream(name); }

    private void WriteAsset(string name)
    {
        using (var input = Asset(name))
        using (var output = File.Create(Path.Combine(work, name)))
            input.CopyTo(output);
    }

    private static BitmapImage Bitmap(string name)
    {
        using (var stream = Asset(name))
        {
            var bitmap = new BitmapImage();
            bitmap.BeginInit();
            bitmap.CacheOption = BitmapCacheOption.OnLoad;
            bitmap.StreamSource = stream;
            bitmap.EndInit();
            bitmap.Freeze();
            return bitmap;
        }
    }

    private void Crop(BitmapSource atlas, string name, int x, int y, int width, int height)
    {
        Get<Image>(name).Source = new CroppedBitmap(atlas, new Int32Rect(x, y, width, height));
    }

    private void ContrastChanged(object sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName != "HighContrast") return;
        window.Dispatcher.Invoke(new Action(delegate { ConfigureContrast(); SetCaptionTheme(); AdaptLayout(); }));
    }

    private void SetCaptionTheme()
    {
        int dark = SystemParameters.HighContrast ? 0 : 1;
        var handle = new System.Windows.Interop.WindowInteropHelper(window).Handle;
        DwmSetWindowAttribute(handle, 20, ref dark, sizeof(int));
    }

    private void ConfigureContrast()
    {
        string[] roles = { "Well", "Panel", "Surface", "Border", "Text", "Muted", "Accent", "Action", "Focus", "Warning", "Positive" };
        string[] colors = { "#18191D", "#1E1F22", "#27292E", "#42464E", "#DFE1E5", "#8B919B", "#3574F0", "#263E6E", "#8DB4FF", "#EDBA76", "#74D8A1" };
        Brush[] system = { SystemColors.WindowBrush, SystemColors.WindowBrush, SystemColors.WindowBrush,
            SystemColors.WindowTextBrush, SystemColors.WindowTextBrush, SystemColors.WindowTextBrush,
            SystemColors.HighlightBrush, SystemColors.WindowBrush, SystemColors.HighlightBrush,
            SystemColors.WindowTextBrush, SystemColors.WindowTextBrush };
        for (int i = 0; i < roles.Length; i++)
            window.Resources[roles[i]] = SystemParameters.HighContrast
                ? system[i] : new SolidColorBrush((Color)ColorConverter.ConvertFromString(colors[i]));
    }

    private void AdaptLayout()
    {
        bool compact = window.ActualWidth < 790;
        foreach (string name in new[] { "Planet", "Flag", "Astronaut", "Heart", "Star" })
        {
            var image = Get<Image>(name);
            image.Visibility = !SystemParameters.HighContrast && (!compact || name == "Planet" || name == "Flag")
                ? Visibility.Visible : Visibility.Collapsed;
            if (name == "Planet") image.Width = compact ? 50 : 154;
            if (name == "Flag") image.Width = compact ? 38 : 82;
            if (name == "Planet" || name == "Flag")
                image.Margin = new Thickness(compact ? 24 : 30, compact ? 10 : 24, 24, 0);
        }
        Get<Border>("Card").Margin = compact ? new Thickness(16, 68, 16, 22) : new Thickness(24, 28, 24, 28);
    }

    private static string DefaultDestination()
    {
        using (var key = Registry.CurrentUser.OpenSubKey(RegistryKey))
        {
            var known = key == null ? null : key.GetValue("InstallLocation") as string;
            if (!String.IsNullOrEmpty(known) && Path.IsPathRooted(known) && File.Exists(Path.Combine(known, "AdaEditor.exe")))
                return known;
        }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Ada Studio");
    }

    private string InstalledVersion()
    {
        var file = Path.Combine(destination, "release.json");
        if (!File.Exists(file)) return "";
        var match = Regex.Match(File.ReadAllText(file), "\"version\"\\s*:\\s*\"([A-Za-z0-9._+-]+)\"");
        return match.Success ? match.Groups[1].Value.TrimStart('v') : "";
    }

    private void ShowReady()
    {
        var installed = InstalledVersion();
        bool existing = File.Exists(Path.Combine(destination, "AdaEditor.exe"));
        Show("Windows x64  ·  " + version, "Ada Studio",
            installed == version ? T("Version " + version + " is already installed here.", "Версия " + version + " уже установлена в этой папке.") :
            installed != "" ? T("Update from " + installed + " to " + version + ".", "Обновление с " + installed + " до " + version + ".") :
            T("Install for your Windows account.", "Установка для вашей учётной записи Windows."),
            installed == version ? T("Reinstall", "Переустановить") :
            existing ? T("Update", "Обновить") : T("Install", "Установить"), "Muted", true);
        Get<TextBlock>("Heading").FontFamily = new FontFamily(new Uri(work + Path.DirectorySeparatorChar), "./#Cal Sans");
        Get<TextBlock>("Heading").FontSize = 53;
        Get<Button>("Browse").Visibility = existing ? Visibility.Collapsed : Visibility.Visible;
    }

    private void ChooseFolder(object sender, RoutedEventArgs args)
    {
        using (var picker = new Forms.FolderBrowserDialog())
        {
            picker.SelectedPath = destination;
            if (picker.ShowDialog() != Forms.DialogResult.OK) return;
            destination = picker.SelectedPath;
            ShowReady();
        }
    }

    private void Show(string status, string heading, string explanation, string primary, string role, bool showPath)
    {
        var label = Get<TextBlock>("Status");
        label.Text = status;
        label.SetResourceReference(TextBlock.ForegroundProperty, role);
        var symbol = Get<TextBlock>("StatusIcon");
        symbol.Text = role == "Warning" ? "\uE002" : role == "Positive" ? "\uE86C" : "";
        symbol.SetResourceReference(TextBlock.ForegroundProperty, role);
        symbol.Visibility = symbol.Text == "" ? Visibility.Collapsed : Visibility.Visible;
        var title = Get<TextBlock>("Heading");
        title.FontFamily = window.FontFamily;
        title.FontSize = 33;
        title.Text = heading;
        Get<TextBlock>("Description").Text = explanation;
        Get<TextBlock>("Detail").Text = "";
        Get<TextBox>("Folder").Text = destination;
        Get<StackPanel>("PathPanel").Visibility = showPath ? Visibility.Visible : Visibility.Collapsed;
        Get<Button>("Browse").Visibility = Visibility.Collapsed;
        Get<Button>("Primary").Content = primary;
        Get<Button>("Primary").Visibility = primary == null ? Visibility.Collapsed : Visibility.Visible;
        Get<Button>("Back").Content = done ? T("Close", "Закрыть") : T("Cancel", "Отмена");
        Get<Button>("Back").IsEnabled = !switching;
        Get<ProgressBar>("Progress").Visibility = Visibility.Collapsed;
    }

    private async void PrimaryClicked(object sender, RoutedEventArgs args)
    {
        if (working) return;
        if (done)
        {
            try
            {
                Process.Start(new ProcessStartInfo(Path.Combine(destination, "AdaEditor.exe")) { WorkingDirectory = destination });
                window.Close();
            }
            catch (Exception error) { Get<TextBlock>("Detail").Text = error.Message; }
            return;
        }
        working = true;
        switching = false;
        Show(T("Checking the installation folder", "Проверяем папку установки"), "Ada Studio",
            T("Checking whether Studio is running.", "Проверяем, закрыта ли Studio."), null, "Muted", false);

        string result = "";
        try
        {
            result = await Task.Run(delegate
            {
                var preflight = RunService(true);
                if (preflight != "") return preflight;
                cancellation.Token.ThrowIfCancellationRequested();
                var payload = Path.Combine(work, "payload");
                if (!Directory.Exists(payload)) ExtractPayload(payload);
                cancellation.Token.ThrowIfCancellationRequested();
                window.Dispatcher.Invoke(new Action(delegate
                {
                    Show(T("Preparing installation", "Подготавливаем установку"), "Ada Studio",
                        T("Staging the new files.", "Подготавливаем новую версию во временной папке."), null, "Muted", false);
                }));
                return RunService(false);
            });
        }
        catch (OperationCanceledException) { result = "ADA_SETUP_CANCELLED"; }
        catch (Exception error) { result = error.Message; }
        finally { working = false; switching = false; }

        bool keptBackup = result.StartsWith("ADA_SETUP_BACKUP:", StringComparison.Ordinal);
        bool registrationWarning = result.EndsWith("ADA_SETUP_REGISTRATION_WARNING", StringComparison.Ordinal);
        bool installed = result == "" || keptBackup || result == "ADA_SETUP_REGISTRATION_WARNING";
        if (result.Contains("ADA_SETUP_CANCELLED") ||
            (cancellation.IsCancellationRequested && !installed && !result.Contains("ADA_SETUP_RECOVERY:")))
        {
            window.Close();
            return;
        }
        if (result.Contains("ADA_STUDIO_BUSY"))
        {
            var library = Regex.Match(result, @"ADA_STUDIO_BUSY: ([^\r\n]+?\.dll) is in use(?: by ([^\.\r\n]+))?", RegexOptions.IgnoreCase);
            Show(T("Waiting to replace files", "Ожидание замены файлов"),
                library.Success ? T("A Studio file is in use", "Файл Studio занят") : T("Close Ada Studio", "Закройте Ada Studio"),
                library.Success ? T("Save your work and close the program using this file.", "Сохраните работу и закройте программу, которая использует этот файл.") :
                T("Save your work and close all copies of Ada Studio in this folder. If Studio is still running in the background, close it from Task Manager.",
                  "Сохраните работу и закройте все экземпляры Ada Studio из этой папки. Если редактор остался в фоне, завершите его в Диспетчере задач."),
                T("Check again", "Проверить снова"), "Warning", false);
            if (library.Success) Get<TextBlock>("Detail").Text = library.Groups[1].Value +
                (library.Groups[2].Success ? " · " + library.Groups[2].Value : "");
        }
        else if (result.Contains("ADA_SETUP_RECOVERY:"))
        {
            Show(T("Setup paused", "Установка остановлена"), T("Previous version preserved", "Предыдущая версия сохранена"),
                T("Windows could not restore the previous folder. Your previous files are in the backup below.",
                  "Windows не смогла вернуть прежнюю папку. Файлы предыдущей версии сохранены в резервной папке."), null, "Warning", false);
            Get<TextBlock>("Detail").Text = result.Substring(result.IndexOf("ADA_SETUP_RECOVERY:", StringComparison.Ordinal) + "ADA_SETUP_RECOVERY:".Length).Trim();
        }
        else if (result.StartsWith("ADA_SETUP_ERROR:", StringComparison.Ordinal))
        {
            Show(T("Setup paused", "Установка остановлена"), T("Could not install Ada Studio", "Не удалось установить Ada Studio"),
                T("Check the installation folder, then try again.", "Проверьте папку установки и повторите попытку."),
                T("Try again", "Повторить"), "Warning", true);
            Get<Button>("Browse").Visibility = Visibility.Visible;
            Get<TextBlock>("Detail").Text = result.Substring("ADA_SETUP_ERROR:".Length);
        }
        else if (installed)
        {
            done = true;
            Show(T("Installation complete", "Установка завершена"), T("Ada Studio is ready", "Ada Studio готова"),
                T("Version " + version + " is ready to open.", "Версия " + version + " готова к запуску."),
                T("Open Studio", "Открыть Studio"), "Positive", true);
            var detail = Get<TextBlock>("Detail");
            if (keptBackup)
                detail.Text = T("Previous files were kept in: ", "Предыдущие файлы сохранены в папке: ") +
                    result.Split('\n')[0].Substring("ADA_SETUP_BACKUP:".Length);
            if (registrationWarning)
                detail.Text += (detail.Text == "" ? "" : "\n") +
                    T("Windows could not update the uninstall entry.", "Windows не смогла обновить запись об удалении приложения.");
        }
        else
        {
            Show(T("Setup paused", "Установка остановлена"), T("Could not install Ada Studio", "Не удалось установить Ada Studio"),
                T("Check the installation folder, then try again.", "Проверьте папку установки и повторите попытку."),
                T("Try again", "Повторить"), "Warning", true);
            Get<Button>("Browse").Visibility = Visibility.Visible;
            Get<TextBlock>("Detail").Text = result;
        }
        Get<Button>("Primary").Focus();
    }

    private void ExtractPayload(string payload)
    {
        window.Dispatcher.Invoke(new Action(delegate
        {
            Show(T("Extracting files", "Распаковка файлов"), "Ada Studio",
                T("Preparing the new version in a temporary folder.", "Подготавливаем новую версию во временной папке."),
                null, "Muted", false);
            Get<ProgressBar>("Progress").Value = 0;
            Get<ProgressBar>("Progress").Visibility = Visibility.Visible;
        }));
        Directory.CreateDirectory(payload);
        try
        {
            using (var stream = Asset("payload.zip"))
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                var files = zip.Entries.Where(entry => entry.Name != "").ToArray();
                var total = files.Sum(entry => entry.Length);
                long extracted = 0;
                int lastPercent = -1;
                foreach (var entry in files)
                {
                    cancellation.Token.ThrowIfCancellationRequested();
                    var firstSlash = entry.FullName.IndexOf('/');
                    if (firstSlash < 0) throw new InvalidDataException("Unexpected Studio archive layout.");
                    var relative = entry.FullName.Substring(firstSlash + 1);
                    if (relative.Split('/').Any(part => part.Length == 0 || part == "." || part == ".." ||
                        part.EndsWith(".") || part.EndsWith(" ") || part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0))
                        throw new InvalidDataException("Unexpected path in the Studio archive.");
                    var target = Path.GetFullPath(Path.Combine(payload, relative));
                    if (!target.StartsWith(payload + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("Unexpected path in the Studio archive.");
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    entry.ExtractToFile(target, false);
                    extracted += entry.Length;
                    int percent = total == 0 ? 100 : (int)(extracted * 100 / total);
                    if (percent == lastPercent) continue;
                    lastPercent = percent;
                    window.Dispatcher.Invoke(new Action(delegate { Get<ProgressBar>("Progress").Value = percent; }));
                }
            }
        }
        catch { Directory.Delete(payload, true); throw; }
    }

    private static string Quote(string value) { return "'" + value.Replace("'", "''") + "'"; }

    private string RunService(bool check)
    {
        string command = "$ErrorActionPreference='Stop'; [Console]::OutputEncoding=[Text.Encoding]::UTF8; & " +
            Quote(Path.Combine(work, "install_studio_windows.ps1")) + " -InstallDirectory " + Quote(destination) +
            (check ? " -CheckOnly" : " -SourcePath " + Quote(Path.Combine(work, "payload")) +
                " -CancelFile " + Quote(Path.Combine(work, "cancel")) +
                " -SetupUninstaller " + Quote(Path.Combine(work, "Uninstall-AdaStudio.ps1")));
        string encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(command));
        string exe = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var info = new ProcessStartInfo(exe, "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " + encoded)
        {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
        };
        using (var process = Process.Start(info))
        {
            string backup = "";
            bool registrationWarning = false;
            var errorRead = process.StandardError.ReadToEndAsync();
            string line;
            while ((line = process.StandardOutput.ReadLine()) != null)
            {
                if (line.StartsWith("ADA_SETUP_BACKUP:", StringComparison.Ordinal)) backup = line;
                if (line == "ADA_SETUP_REGISTRATION_WARNING") registrationWarning = true;
                if (line != "ADA_SETUP_SWITCHING") continue;
                window.Dispatcher.Invoke(new Action(delegate
                {
                    switching = true;
                    Show(T("Switching versions", "Замена версии"), "Ada Studio",
                        T("Finishing the installation.", "Завершаем установку."), null, "Muted", false);
                }));
            }
            process.WaitForExit();
            var error = errorRead.GetAwaiter().GetResult();
            if (process.ExitCode == 0)
                return backup + (registrationWarning ? (backup == "" ? "" : "\n") + "ADA_SETUP_REGISTRATION_WARNING" : "");
            // EncodedCommand can produce CLIXML. Keep the error message, while preserving our stable status markers.
            if (error.StartsWith("#< CLIXML", StringComparison.Ordinal))
            {
                var match = Regex.Match(error, "<S S=\"Error\">([^<]+)");
                if (match.Success) error = System.Net.WebUtility.HtmlDecode(match.Groups[1].Value).Replace("_x000D__x000A_", "\n");
            }
            return "ADA_SETUP_ERROR:" + error.Trim();
        }
    }
}
