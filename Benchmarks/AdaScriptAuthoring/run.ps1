# PowerShell 7, Windows x64. Start from the root of AdaEngine.
$ErrorActionPreference = 'Stop'
if (!(Test-Path 'Sources/AdaScriptCompilerCore')) { throw 'Run this from the AdaEngine root' }
$p = Join-Path $PWD ('.build-tools/ada-probe-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $p | Out-Null
Write-Output "Results folder is $p"
foreach ($source in @('Damage.ada','vm.c','frontend.swift','check.swift')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $source) -Destination $p
}
@{
    revision = (git rev-parse HEAD)
    changes = (git -c core.fsmonitor=false status --short -- Sources/AdaScriptCompilerCore Sources/gravity-lang Benchmarks/AdaScriptAuthoring)
    hostOS = [System.Environment]::OSVersion.VersionString
    processor = $env:PROCESSOR_IDENTIFIER
    swift = (swiftc --version)
    clang = (clang --version)
    warmups = 5
    iterations = 51
    batches = 3
    fixtureHashes = (Get-FileHash Editor/WebUI/assets/starter/ThirdPerson.ada,Editor/Tests/AdaEditorTests/Fixtures/MedievalArena/Sources/*.ada | Select-Object Path,Hash)
} | ConvertTo-Json -Depth 4 | Set-Content "$p/environment.json"
$files=(Get-ChildItem Sources/AdaScriptCompilerCore/*.swift).FullName; swiftc -package-name AdaEngine -module-cache-path "$p/cache" -O -whole-module-optimization -swift-version 6 -parse-as-library -emit-module -emit-module-path "$p/AdaScriptCompilerCore.swiftmodule" -module-name AdaScriptCompilerCore -emit-object -o "$p/fast.obj" $files
if ($LASTEXITCODE -ne 0) { throw 'Compiler core build failed' }
swiftc -module-cache-path "$p/cache" -O -swift-version 6 -I $p "$p/frontend.swift" "$p/fast.obj" -o "$p/frontend.exe"
if ($LASTEXITCODE -ne 0) { throw 'Swift timing probe build failed' }
swiftc -module-cache-path "$p/cache" -O -swift-version 6 -I $p "$p/check.swift" "$p/fast.obj" -o "$p/check.exe"
if ($LASTEXITCODE -ne 0) { throw 'Swift diagnostic probe build failed' }
& "$p/check.exe" "$p/Damage.ada" | Tee-Object "$p/check.txt"
if ($LASTEXITCODE -ne 0) { throw 'Diagnostic probe failed' }
$src='Sources/gravity-lang/src'; $inc=@('compiler','runtime','shared','utils','optionals') | ForEach-Object { "-I$src/$_" }; $c=(Get-ChildItem "$src/*/*.c" | Where-Object { $_.Directory.Name -ne 'cli' }).FullName; clang -O2 -std=gnu99 -D_CRT_SECURE_NO_WARNINGS $inc $c "$p/vm.c" -o "$p/vm.exe" -lShlwapi
if ($LASTEXITCODE -ne 0) { throw 'Gravity probe build failed' }
foreach($n in 1..3) {
    & "$p/frontend.exe" > "$p/front-$n.csv"
    if($LASTEXITCODE -ne 0){throw "Compiler core run failed"}
    & "$p/vm.exe" "$p/Damage.ada.lowered" > "$p/runtime-$n.csv"
    if($LASTEXITCODE -ne 0){throw "Gravity check or run failed ($LASTEXITCODE)"}
}
$rows = foreach ($n in 1..3) {
    foreach ($file in @("front-$n", "runtime-$n")) {
        Import-Csv "$p/$file.csv" | Select-Object @{n='run';e={$n}},case,iteration,ms,result,collections,gc_ms
    }
}
$groups=$rows | Group-Object case
if($groups.Count -ne 23){throw 'Missing benchmark case'}
$summary=foreach($g in $groups) {
    $sorted=$g.Group | Sort-Object {[double]$_.ms}
    if($sorted.Count -ne 153 -or ($sorted.result | Sort-Object -Unique).Count -ne 1){throw "Unexpected sample or result for $($g.Name)"}
    $gc=$sorted | Sort-Object {[double]$_.gc_ms}
    [PSCustomObject]@{test=$g.Name; p50_ms=$sorted[76].ms; p95_ms=$sorted[145].ms; result=$sorted[0].result; gc_count=($sorted.collections | Sort-Object -Unique) -join '-'; gc_p50_ms=$gc[76].gc_ms}
}
$rows | Export-Csv "$p/samples.csv"
$summary | Export-Csv "$p/summary.csv"
$summary | Format-Table
