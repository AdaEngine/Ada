$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$base = 'https://api.github.com/repos/AdaEngine/Ada/releases'
$headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'Ada-Studio-CLI' }
$selector = $env:ADA_STUDIO_INSTALL_TAG
$destination = $env:ADA_STUDIO_INSTALL_DESTINATION
$json = $env:ADA_STUDIO_INSTALL_JSON -eq '1'
$work = $null
$installed = $null

function Find-Distribution($release) {
    if ($release.draft -or $release.tag_name -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]{0,79}$') { return }
    $name = 'AdaStudio-' + $release.tag_name + '-windows-x86_64.zip'
    $archives = @($release.assets | Where-Object { $_.name -ceq $name -and $_.state -eq 'uploaded' })
    $digests = @($release.assets | Where-Object { $_.name -ceq ($name + '.sha256') -and $_.state -eq 'uploaded' })
    if ($archives.Count -ne 1 -or $digests.Count -ne 1) { return }
    [pscustomobject]@{ Tag = $release.tag_name; Name = $name; Archive = $archives[0]; Digest = $digests[0] }
}

function Download-Asset($asset, $path) {
    $uri = [Uri]$asset.browser_download_url
    if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'github.com' -or
        $uri.AbsolutePath -notmatch '^/AdaEngine/(Ada|AdaEngine)/releases/download/') {
        throw 'Unexpected release download address.'
    }
    Invoke-WebRequest -UseBasicParsing -Uri $uri -UserAgent 'Ada-Studio-CLI' -OutFile $path -TimeoutSec 600
}

function Expand-Distribution($zipPath, $directory, $top) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $zip.Entries) {
            $path = $entry.FullName
            if (!$path.StartsWith($top + '/', [StringComparison]::Ordinal) -or $path.Contains('\')) {
                throw 'Unexpected path in Studio release archive.'
            }
            $relative = $path.Substring($top.Length + 1)
            if ($relative.EndsWith('/')) { continue }
            foreach ($part in $relative.Split('/')) {
                if (!$part -or $part -match '[<>:"|?*\x00-\x1f]' -or $part -match '[ .]$' -or
                    $part -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
                    throw 'Unsafe path in Studio release archive.'
                }
            }
            if (($entry.ExternalAttributes -shr 16 -band 0xF000) -notin @(0, 0x8000) -or !$names.Add($relative)) {
                throw 'Unexpected entry type or duplicate path in Studio release archive.'
            }
            $file = [IO.Path]::Combine($directory, $relative.Replace('/', '\'))
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file)) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $false)
        }
    } finally { $zip.Dispose() }
    foreach ($required in @('AdaEditor.exe', 'adastudio.exe', 'BuildSDK/sdk.json')) {
        if (!(Test-Path -LiteralPath (Join-Path $directory $required) -PathType Leaf)) {
            throw "Release archive is missing $required."
        }
    }
}

try {
    if (!$selector -or $selector -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]{0,79}$') {
        throw 'Use adastudio install latest or adastudio install <release-tag>.'
    }
    $distribution = $null
    if ($selector -ceq 'latest') {
        for ($page = 1; !$distribution; $page++) {
            $response = Invoke-RestMethod -Headers $headers -Uri ('{0}?per_page=100&page={1}' -f $base, $page) -TimeoutSec 30
            $releases = @($response)
            foreach ($release in $releases) {
                if (!$release.prerelease) { $distribution = Find-Distribution $release }
                if ($distribution) { break }
            }
            if ($releases.Count -lt 100) { break }
        }
    } else {
        $release = Invoke-RestMethod -Headers $headers -Uri ($base + '/tags/' + [Uri]::EscapeDataString($selector)) -TimeoutSec 30
        $distribution = Find-Distribution $release
    }
    if (!$distribution) { throw 'No Windows x64 distribution with a published checksum was found.' }
    $folder = $distribution.Name.Substring(0, $distribution.Name.Length - 4)
    $root = Join-Path $env:LOCALAPPDATA 'Programs/AdaStudio'
    if (!$destination) { $destination = Join-Path $root $folder }
    $destination = [IO.Path]::GetFullPath($destination)
    if (Test-Path -LiteralPath $destination) { throw 'The installation destination already exists. Choose a new directory.' }
    $parent = Split-Path -Parent $destination
    if (!(Test-Path -LiteralPath $parent -PathType Container)) {
        [IO.Directory]::CreateDirectory($parent) | Out-Null
    }
    $work = Join-Path $parent ('.ada-install-' + [Guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($work) | Out-Null
    $zip = Join-Path $work 'studio.zip'
    $sha = Join-Path $work 'studio.sha256'
    Download-Asset $distribution.Digest $sha
    $match = [regex]::Match([IO.File]::ReadAllText($sha).Trim(), '^([a-fA-F0-9]{64})\s+\*?' + [regex]::Escape($distribution.Name) + '$')
    if (!$match.Success) { throw 'The release checksum is invalid.' }
    Download-Asset $distribution.Archive $zip
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ine $match.Groups[1].Value) { throw 'The release checksum did not match.' }
    $staged = Join-Path $work 'Studio'
    [IO.Directory]::CreateDirectory($staged) | Out-Null
    Expand-Distribution $zip $staged $folder
    [IO.Directory]::Move($staged, $destination)
    $installed = $destination
    if ($json) {
        @{ ok = $true; command = 'install'; tag = $distribution.Tag; installedPath = $installed } | ConvertTo-Json -Compress
    } else {
        Write-Output ("Installed Ada Studio {0} at {1}" -f $distribution.Tag, $installed)
    }
} catch {
    if ($json) {
        @{ ok = $false; command = 'install'; error = $_.Exception.Message } | ConvertTo-Json -Compress
    } else {
        [Console]::Error.WriteLine($_.Exception.Message)
    }
    exit 4
} finally {
    if ($work -and [IO.Directory]::Exists($work)) {
        [IO.Directory]::Delete($work, $true)
    }
}
