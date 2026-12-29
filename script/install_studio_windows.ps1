# Build and install standalone Ada Studio, or install an extracted release directory.
<#
.SYNOPSIS
Installs Ada Studio for the current Windows user, without administrator rights.
.EXAMPLE
./script/install_studio_windows.ps1
.EXAMPLE
./script/install_studio_windows.ps1 -SourcePath 'D:/Downloads/AdaStudio-v1-windows-x86_64'
#>
[CmdletBinding()]
param(
    [string]$SourcePath,
    [string]$InstallDirectory = (Join-Path $env:LOCALAPPDATA 'Programs/Ada Studio'),
    [string]$ScratchPath,
    [ValidateRange(1, 64)][int]$Jobs = 2,
    [switch]$NoShortcut,
    [switch]$Launch,
    [switch]$CheckOnly,
    [switch]$AcquireUninstallLock,
    [string]$CancelFile,
    [string]$SetupUninstaller
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'This installer requires Windows.' }

if (-not ('AdaStudioSetupPaths' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
using System.Text;
public static class AdaStudioSetupPaths {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern uint GetLongPathName(string path, StringBuilder buffer, uint size);
}
'@
}

function Get-StudioFullPath([string]$Path) {
    # Resolve existing ancestors too: %TEMP% can contain an 8.3 alias of the user folder.
    $full = [IO.Path]::GetFullPath($Path)
    if (Test-Path -LiteralPath $full) {
        $buffer = [Text.StringBuilder]::new(32768)
        $length = [AdaStudioSetupPaths]::GetLongPathName($full, $buffer, [uint32]$buffer.Capacity)
        if ($length -gt 0 -and $length -lt $buffer.Capacity) { return $buffer.ToString().TrimEnd('\', '/') }
        return (Resolve-Path -LiteralPath $full).ProviderPath.TrimEnd('\', '/')
    }
    $parent = [IO.Path]::GetDirectoryName($full)
    if (-not $parent) { throw "Cannot resolve installation path: $Path" }
    return Join-Path (Get-StudioFullPath $parent) ([IO.Path]::GetFileName($full))
}

function Assert-StudioDirectory([string]$Directory) {
    foreach ($relative in @('AdaEditor.exe', 'adastudio.exe', 'BuildSDK/sdk.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Directory $relative) -PathType Leaf)) {
            throw "Incomplete Studio distribution: missing $relative in $Directory. Use the complete extracted release."
        }
    }
    foreach ($relative in @('AdaEditor_AdaEditor.resources/Assets', 'AdaEngine_AdaRender.resources')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Directory $relative) -PathType Container)) {
            throw "Incomplete Studio distribution: missing $relative in $Directory."
        }
    }
}

function Remove-InstallerDirectory([string]$Directory, [string]$Parent) {
    # Only remove the installer's own uniquely named siblings, never a supplied path.
    $full = [IO.Path]::GetFullPath($Directory)
    if ([IO.Path]::GetDirectoryName($full) -ne $Parent -or
        [IO.Path]::GetFileName($full) -notmatch '^\.ada-studio-(stage|backup|build)-[a-f0-9]{32}$') {
        throw "Refusing to remove an unexpected installer path: $full"
    }
    if (Test-Path -LiteralPath $full) { Remove-Item -LiteralPath $full -Recurse -Force }
}

function Assert-StudioClosed([string]$Directory) {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return }
    $prefix = $Directory + '\'
    foreach ($process in Get-Process) {
        $processPath = $process.Path
        if ($processPath -and $processPath.Contains('~')) { $processPath = Get-StudioFullPath $processPath }
        if ($processPath -and $processPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'ADA_STUDIO_BUSY: Close Ada Studio and its command-line tools before updating this installation.'
        }
        try {
            $modules = $process.Modules
        } catch [System.ComponentModel.Win32Exception], [InvalidOperationException] {
            # A process can exit or be inaccessible to the current user.
            continue
        }
        foreach ($module in $modules) {
            $modulePath = $module.FileName
            if ($modulePath -and $modulePath.Contains('~')) { $modulePath = Get-StudioFullPath $modulePath }
            if ($modulePath -and $modulePath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                throw "ADA_STUDIO_BUSY: $($module.ModuleName) is in use by $($process.ProcessName)."
            }
        }
    }
    foreach ($library in Get-ChildItem -LiteralPath $Directory -Filter '*.dll' -File) {
        try {
            $handle = [IO.File]::Open($library.FullName, 'Open', 'Read', 'None')
            $handle.Dispose()
        } catch [IO.IOException] {
            $code = $_.Exception.HResult -band 0xffff
            if ($code -in 32, 33) { throw "ADA_STUDIO_BUSY: $($library.Name) is in use." }
            throw
        }
    }
}

function Assert-NotCancelled {
    if ($CancelFile -and (Test-Path -LiteralPath $CancelFile)) { throw 'ADA_SETUP_CANCELLED' }
}

function Assert-InstallDestination([string]$Directory) {
    if (-not (Test-Path -LiteralPath $Directory)) { return }
    $item = Get-Item -LiteralPath $Directory -Force
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'InstallDirectory must be a regular folder, not a file, link or junction.'
    }
    if (Get-ChildItem -LiteralPath $Directory -Force | Select-Object -First 1) { Assert-StudioDirectory $Directory }
}

function Open-StudioInstallLock([string]$Directory) {
    $digest = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($digest.ComputeHash([Text.Encoding]::Unicode.GetBytes($Directory.ToUpperInvariant()))).Replace('-', '')
    } finally {
        $digest.Dispose()
    }
    $mutex = [Threading.Mutex]::new($false, "Local\AdaStudioSetup-$key")
    try {
        try { $acquired = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'Another Ada Studio installer or uninstaller is already using this folder.' }
        return $mutex
    } catch {
        $mutex.Dispose()
        throw
    }
}

$studioDestination = Get-StudioFullPath $InstallDirectory
$studioParent = [IO.Path]::GetDirectoryName($studioDestination)
if (-not $studioParent -or $studioDestination -eq [IO.Path]::GetPathRoot($studioDestination).TrimEnd('\')) {
    throw 'InstallDirectory must be an application folder, not a drive root.'
}
Assert-InstallDestination $studioDestination
Assert-StudioClosed $studioDestination
if ($CheckOnly) { return }
if ($AcquireUninstallLock) { return Open-StudioInstallLock $studioDestination }
Assert-NotCancelled
$studioStage = Join-Path $studioParent ('.ada-studio-stage-' + [guid]::NewGuid().ToString('N'))
$studioBackup = Join-Path $studioParent ('.ada-studio-backup-' + [guid]::NewGuid().ToString('N'))
$studioBuildParent = Get-StudioFullPath ([IO.Path]::GetTempPath())
$studioBuild = Join-Path $studioBuildParent ('.ada-studio-build-' + [guid]::NewGuid().ToString('N'))
$studioInstalled = $false
$installLock = Open-StudioInstallLock $studioDestination
try {
    if (-not $SourcePath -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'AdaEditor.exe'))) {
        $SourcePath = $PSScriptRoot
    }
    if (-not $SourcePath) {
        $studioBuilder = Join-Path $PSScriptRoot 'build_studio_windows.ps1'
        if (-not (Test-Path -LiteralPath $studioBuilder)) { throw 'Provide -SourcePath with a complete Studio distribution.' }
        $studioBin = (& $studioBuilder -Configuration release -ScratchPath $ScratchPath -Jobs $Jobs | Select-Object -Last 1).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'Studio build failed.' }
        $SourcePath = (& python (Join-Path $PSScriptRoot 'package_studio_windows.py') `
            --bin $studioBin --compiler-root $env:ADAENGINE_GRAVITY_PACKAGE_PATH `
            --output $studioBuild --version local-install --stage-only | Select-Object -Last 1).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'Studio packaging failed.' }
    }
    $studioSource = Get-StudioFullPath $SourcePath
    Assert-StudioDirectory $studioSource
    if ($studioSource -eq $studioDestination -or
        $studioSource.StartsWith($studioDestination + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $studioDestination.StartsWith($studioSource + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'SourcePath and InstallDirectory must be separate, non-overlapping directories.'
    }
    New-Item -ItemType Directory -Path $studioParent -Force | Out-Null
    New-Item -ItemType Directory -Path $studioStage | Out-Null
    foreach ($item in Get-ChildItem -LiteralPath $studioSource -Force) {
        Assert-NotCancelled
        Copy-Item -LiteralPath $item.FullName -Destination $studioStage -Recurse -Force
    }
    Assert-StudioDirectory $studioStage
    $registryPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AdaStudioStandalone'
    $registerUninstall = [bool]$SetupUninstaller
    $oldUninstaller = Join-Path $studioDestination 'Uninstall-AdaStudio.ps1'
    $oldInstallManifest = Join-Path $studioDestination '.ada-studio-installed.json'
    if (-not $SetupUninstaller -and (Test-Path -LiteralPath $oldUninstaller -PathType Leaf) -and
        (Test-Path -LiteralPath $oldInstallManifest -PathType Leaf)) {
        $SetupUninstaller = $oldUninstaller
        $registration = Get-ItemProperty -LiteralPath $registryPath -ErrorAction SilentlyContinue
        $registerUninstall = $registration -and $registration.InstallLocation -eq $studioDestination
    }
    $version = $null
    $stagedReceipt = Join-Path $studioStage 'release.json'
    if ($registerUninstall -and (Test-Path -LiteralPath $stagedReceipt -PathType Leaf)) {
        $version = (Get-Content -LiteralPath $stagedReceipt -Raw | ConvertFrom-Json).version
    }
    if ($registerUninstall -and -not $version) {
        throw 'Incomplete Studio distribution: missing the release version in release.json.'
    }
    if ($SetupUninstaller) {
        Copy-Item -LiteralPath $SetupUninstaller -Destination (Join-Path $studioStage 'Uninstall-AdaStudio.ps1')
        $manifest = @(Get-ChildItem -LiteralPath $studioStage -File -Recurse -Force | ForEach-Object {
            $_.FullName.Substring($studioStage.Length + 1)
        })
        $manifest += '.ada-studio-installed.json'
        ConvertTo-Json -InputObject $manifest -Compress | Set-Content -LiteralPath (Join-Path $studioStage '.ada-studio-installed.json') -Encoding UTF8
    }
    if ($CancelFile) { [Console]::WriteLine('ADA_SETUP_SWITCHING') }
    if (Test-Path -LiteralPath $studioDestination) {
        Assert-InstallDestination $studioDestination
        Assert-StudioClosed $studioDestination
        Assert-NotCancelled
        try {
            [IO.Directory]::Move($studioDestination, $studioBackup)
        } catch [IO.IOException] {
            throw 'ADA_STUDIO_BUSY: The existing installation could not be moved. Close Studio and check again.'
        }
    }
    try {
        if (-not (Test-Path -LiteralPath $studioBackup)) { Assert-NotCancelled }
        [IO.Directory]::Move($studioStage, $studioDestination)
        $studioInstalled = $true
    } catch {
        if (Test-Path -LiteralPath $studioBackup) {
            try { [IO.Directory]::Move($studioBackup, $studioDestination) }
            catch { throw "ADA_SETUP_RECOVERY: $studioBackup" }
        }
        throw
    }
    $registrationFailed = $false
    if ($registerUninstall) {
        try {
            $uninstaller = Join-Path $studioDestination 'Uninstall-AdaStudio.ps1'
            $null = New-Item -Path $registryPath -Force
            $properties = @{
                DisplayName = 'Ada Studio'; Publisher = 'AdaEngine'; DisplayVersion = $version
                InstallLocation = $studioDestination
                DisplayIcon = (Join-Path $studioDestination 'AdaEditor.exe')
                UninstallString = '"' + (Join-Path $PSHOME 'powershell.exe') + '" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $uninstaller + '"'
            }
            foreach ($property in $properties.GetEnumerator()) {
                $null = New-ItemProperty -Path $registryPath -Name $property.Key -Value $property.Value -PropertyType String -Force
            }
        } catch {
            $registrationFailed = $true
            [Console]::WriteLine('ADA_SETUP_REGISTRATION_WARNING')
            Write-Warning "Studio is installed, but uninstall registration could not be updated: $_"
        }
    }
    if ($SetupUninstaller -and (Test-Path -LiteralPath $studioBackup)) {
        $oldManifest = Join-Path $studioBackup '.ada-studio-installed.json'
        $keepBackup = -not (Test-Path -LiteralPath $oldManifest) -and
            [bool](Get-ChildItem -LiteralPath $studioBackup -Force | Select-Object -First 1)
        if (Test-Path -LiteralPath $oldManifest) {
            try {
                $oldFiles = @(Get-Content -LiteralPath $oldManifest -Raw | ConvertFrom-Json)
                $keepBackup = @(
                    Get-ChildItem -LiteralPath $studioBackup -File -Recurse -Force |
                        Where-Object { $_.FullName.Substring($studioBackup.Length + 1) -notin $oldFiles }
                ).Count -gt 0
            } catch { $keepBackup = $true }
        }
        if ($keepBackup -or $registrationFailed) {
            [Console]::WriteLine("ADA_SETUP_BACKUP:$studioBackup")
        } else {
            try { Remove-InstallerDirectory $studioBackup $studioParent }
            catch { [Console]::WriteLine("ADA_SETUP_BACKUP:$studioBackup") }
        }
    } else {
        Remove-InstallerDirectory $studioBackup $studioParent
    }
    if (-not $NoShortcut) {
        try {
            $studioPrograms = [Environment]::GetFolderPath('Programs')
            $studioShell = New-Object -ComObject WScript.Shell
            $studioShortcut = $studioShell.CreateShortcut((Join-Path $studioPrograms 'Ada Studio.lnk'))
            $studioShortcut.TargetPath = Join-Path $studioDestination 'AdaEditor.exe'
            $studioShortcut.WorkingDirectory = $studioDestination
            $studioShortcut.IconLocation = $studioShortcut.TargetPath + ',0'
            $studioShortcut.Save()
        } catch {
            Write-Warning "Studio is installed, but the Start menu shortcut could not be created: $_"
        }
    }
    Write-Host "Installed Ada Studio: $studioDestination"
    if ($Launch) {
        Start-Process -FilePath (Join-Path $studioDestination 'AdaEditor.exe') -WorkingDirectory $studioDestination -WindowStyle Normal
    }
} finally {
    try {
        Remove-InstallerDirectory $studioStage $studioParent
        Remove-InstallerDirectory $studioBuild $studioBuildParent
        if (-not $studioInstalled -and (Test-Path -LiteralPath $studioBackup)) {
            Write-Warning "The previous installation is preserved at $studioBackup"
        }
    } finally {
        $installLock.ReleaseMutex()
        $installLock.Dispose()
    }
}
