param(
    [string]$Root = ".build-tools/realistic-ui-102",
    [string]$VcVars = "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath($Root)
$repo = Join-Path $Root 'gpui'
$revision = 'e7aeb804605e8b220d0213e47617e23a5c258b3b'

function Assert-RealisticUICommand([string]$stage) {
    if ($LASTEXITCODE -ne 0) { throw "$stage failed ($LASTEXITCODE)" }
}

if (-not (Test-Path -LiteralPath 'ada_tool.py')) { throw 'Run this script from the AdaEngine root.' }
New-Item -ItemType Directory -Force -Path "$Root/tmp" | Out-Null
$env:TEMP = "$Root/tmp"
$env:TMP = $env:TEMP
$env:CARGO_TARGET_DIR = "$Root/target"
$env:CARGO_HOME = "$Root/cargo"
$env:RUSTUP_HOME = "$Root/rustup"
$env:ADAENGINE_REALISTIC_UI = '1'
$env:ADAENGINE_HEADLESS = '0'
if (-not (Test-Path -LiteralPath $VcVars)) { throw "Cannot find $VcVars" }
cmd.exe /d /c "call `"$VcVars`" >nul && set" | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process') }
}
Assert-RealisticUICommand 'vcvars64'
if (-not (Test-Path -LiteralPath $repo)) {
    git init $repo
    Assert-RealisticUICommand 'git init'
    git -C $repo fetch --depth 1 https://github.com/zed-industries/gpui.git $revision
    Assert-RealisticUICommand 'GPUI fetch'
    git -C $repo checkout --detach $revision
    Assert-RealisticUICommand 'GPUI checkout'
}
python "$PSScriptRoot/assets.py" $repo "$Root/assets"
Assert-RealisticUICommand 'GPUI assets'
Push-Location $repo
try {
    cargo bench --locked -p gpui_platform --features bench-support --bench realistic_ui --no-run
    Assert-RealisticUICommand 'GPUI build'
} finally {
    Pop-Location
}
swift build --scratch-path "$Root/swift" --configuration release --jobs 10 --disable-automatic-resolution --product RealisticUI
Assert-RealisticUICommand 'AdaUI build'
