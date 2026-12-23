# Smoke-test the native Windows frame loop, including the global DispatchSource timer.
# Use a staged debug Studio and an existing project on a Windows desktop with Vulkan.
param(
    [Parameter(Mandatory)][string]$Studio,
    [Parameter(Mandatory)][string]$Project,
    [ValidateRange(5, 300)][int]$Seconds = 40
)

$ErrorActionPreference = 'Stop'
$editor = (Resolve-Path -LiteralPath (Join-Path $Studio 'AdaEditor.exe')).Path
$root = (Resolve-Path -LiteralPath $Project).Path
if (!(Test-Path -LiteralPath (Join-Path $root '.ada/project.json'))) {
    throw 'Expected a Studio project with .ada/project.json'
}

# The launcher requests a hidden window. Process.MainWindowHandle skips hidden windows.
Add-Type -Name FrameWindow -Namespace StudioTests -MemberDefinition @"
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    public static extern System.IntPtr FindWindow(string className, string title);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    public static extern System.IntPtr SendMessageTimeoutW(System.IntPtr hwnd, uint message, System.IntPtr wParam,
        System.IntPtr lParam, uint flags, uint timeout, out System.IntPtr result);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    public static extern bool PostMessageW(System.IntPtr hwnd, uint message, System.IntPtr wParam, System.IntPtr lParam);
"@

$log = Join-Path ([System.IO.Path]::GetTempPath()) ("AdaFrameTimer-" + [guid]::NewGuid() + ".log")
Write-Verbose "Studio stderr is in $log"
Write-Output "TAP version 13"
Write-Output "1..1"
$process = Start-Process -FilePath $editor -WorkingDirectory $Studio -WindowStyle Hidden `
    -ArgumentList ('"--editor-project=' + $root + '"') -PassThru -RedirectStandardError $log
try {
    if ($process.WaitForExit($Seconds * 1000)) {
        throw ('Studio exited during project opening (0x{0:X8})' -f $process.ExitCode)
    }
    $window = [StudioTests.FrameWindow]::FindWindow("Mado.Swift.Window.$($process.Id)", "Ada Editor")
    $reply = [IntPtr]::Zero
    # Send WM_NULL with SMTO_ABORTIFHUNG to the native event loop.
    if ((Select-String -LiteralPath $log -Pattern 'Unable to open project' -Quiet) -or
        $window -eq [IntPtr]::Zero -or
        [StudioTests.FrameWindow]::SendMessageTimeoutW($window, 0, 0, 0, 2, 5000, [ref]$reply) -eq [IntPtr]::Zero) {
        throw 'Studio did not open a responsive project window'
    }
    Write-Output "# Responsive project window after $Seconds seconds."
    if (![StudioTests.FrameWindow]::PostMessageW($window, 0x0010, 0, 0) -or !$process.WaitForExit(30000) -or $process.ExitCode -ne 0) {
        throw "Studio did not shut down cleanly. Exit code $($process.ExitCode). Log $log"
    }
    Write-Output "ok 1 - Windows Studio frame timer"
    Write-Output "# tests 1"
    Write-Output "# pass 1"
} catch {
    Write-Output "not ok 1 - Windows Studio frame timer"
    Write-Output "# tests 1"
    Write-Output "# fail 1"
    throw
} finally {
    if (!$process.HasExited) { $process.Kill() }
    $process.Dispose()
}
