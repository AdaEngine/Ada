$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
$russian = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'ru'
$title = 'Ada Studio'
$question = if ($russian) { 'Удалить Ada Studio с этого компьютера?' } else { 'Uninstall Ada Studio from this computer?' }
if ([Windows.MessageBox]::Show($question, $title, 'YesNo', 'Question') -ne 'Yes') { return }

$installLock = $null
try {
    $folder = (Resolve-Path -LiteralPath $PSScriptRoot).ProviderPath.TrimEnd('\')
    $registry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AdaStudioStandalone'
    $registered = (Get-ItemProperty -LiteralPath $registry -Name InstallLocation).InstallLocation
    if ($registered -ne $folder) { throw 'This is not the registered Ada Studio installation.' }
    $service = Join-Path $folder 'install_studio_windows.ps1'
    $installLock = & $service -AcquireUninstallLock -InstallDirectory $folder
    & $service -CheckOnly -InstallDirectory $folder
    $manifestPath = Join-Path $folder '.ada-studio-installed.json'
    $entries = @(Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json)
    if ('AdaEditor.exe' -notin $entries -or '.ada-studio-installed.json' -notin $entries) {
        throw 'The Ada Studio installation manifest is incomplete.'
    }
    $directories = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $files = foreach ($entry in $entries) {
        if ([IO.Path]::IsPathRooted($entry)) { throw 'Unsafe path in the installation manifest.' }
        $file = [IO.Path]::GetFullPath((Join-Path $folder $entry))
        if (-not $file.StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Unsafe path in the installation manifest.'
        }
        $parent = [IO.Path]::GetDirectoryName($file)
        while ($parent -ne $folder) {
            $item = Get-Item -LiteralPath $parent -Force -ErrorAction SilentlyContinue
            if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'An installation folder is a link or junction.'
            }
            $null = $directories.Add($parent)
            $parent = [IO.Path]::GetDirectoryName($parent)
        }
        $file
    }
    # Keep the preflight entry point and the identity files until the rest of the payload is gone.
    $finalFiles = @('AdaEditor.exe', 'adastudio.exe', 'BuildSDK\sdk.json', 'install_studio_windows.ps1', 'Uninstall-AdaStudio.ps1') |
        ForEach-Object { Join-Path $folder $_ }
    foreach ($file in @($files | Where-Object { $_ -ne $manifestPath -and $_ -notin $finalFiles }) + $finalFiles) {
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
    }
    Remove-Item -LiteralPath $manifestPath -Force
    foreach ($directory in $directories | Sort-Object Length -Descending) {
        if ((Test-Path -LiteralPath $directory -PathType Container) -and
            -not (Get-ChildItem -LiteralPath $directory -Force | Select-Object -First 1)) {
            Remove-Item -LiteralPath $directory
        }
    }
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Ada Studio.lnk'
    if (Test-Path -LiteralPath $shortcut -PathType Leaf) {
        $shell = New-Object -ComObject WScript.Shell
        if ($shell.CreateShortcut($shortcut).TargetPath -eq (Join-Path $folder 'AdaEditor.exe')) {
            Remove-Item -LiteralPath $shortcut
        }
    }
    Remove-Item -LiteralPath $registry
    $message = if ($russian) { 'Ada Studio удалена.' } else { 'Ada Studio has been uninstalled.' }
    $null = [Windows.MessageBox]::Show($message, $title)
} catch {
    $message = if ($russian -and $_.Exception.Message -like '*ADA_STUDIO_BUSY*') {
        'Закройте все экземпляры Ada Studio и повторите удаление.'
    } else { $_.Exception.Message }
    $null = [Windows.MessageBox]::Show($message, $title, 'OK', 'Error')
} finally {
    if ($installLock) {
        $installLock.ReleaseMutex()
        $installLock.Dispose()
    }
}
