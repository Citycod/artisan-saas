param(
    [string]$AvdName = 'Medium_Phone_API_37.0',
    [switch]$PrepareOnly
)

$ErrorActionPreference = 'Stop'
$sdkRoot = $env:ANDROID_HOME
if (-not $sdkRoot -or -not (Test-Path -LiteralPath (Join-Path $sdkRoot 'emulator\emulator.exe'))) {
    $sdkRoot = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
}
$emulator = Join-Path $sdkRoot 'emulator\emulator.exe'
$adb = Join-Path $sdkRoot 'platform-tools\adb.exe'
$env:ANDROID_HOME = $sdkRoot
$env:ANDROID_SDK_ROOT = $sdkRoot
$avdIndex = Join-Path (Join-Path $env:USERPROFILE '.android\avd') "$AvdName.ini"
if (-not (Test-Path -LiteralPath $emulator) -or
    -not (Test-Path -LiteralPath $adb) -or
    -not (Test-Path -LiteralPath $avdIndex)) {
    throw "Android SDK or AVD '$AvdName' was not found."
}

$avdPathLine = Get-Content -LiteralPath $avdIndex |
    Where-Object { $_ -match '^path=' } | Select-Object -First 1
if (-not $avdPathLine) { throw "The AVD index has no path: $avdIndex" }
$avdPath = $avdPathLine.Substring(5)
$windowSettings = Join-Path $avdPath 'emulator-user.ini'

if (-not $PrepareOnly) {
    # Close only this AVD so its settings cannot overwrite our reset on exit.
    $devices = & $adb devices
    foreach ($device in $devices) {
        if ($device -notmatch '^(emulator-\d+)\s+device') { continue }
        $serial = $Matches[1]
        $runningName = & $adb -s $serial emu avd name 2>$null
        if ($runningName -contains $AvdName) {
            & $adb -s $serial emu kill | Out-Null
            for ($attempt = 0; $attempt -lt 30; $attempt++) {
                Start-Sleep -Seconds 1
                if ((& $adb devices) -notmatch [regex]::Escape($serial)) { break }
            }
        }
    }
}

$otherSettings = if (Test-Path -LiteralPath $windowSettings) {
    @(Get-Content -LiteralPath $windowSettings | Where-Object {
        $_ -notmatch '^\s*window\.(x|y|scale)\s*='
    })
} else { @() }
@('window.x = 40', 'window.y = 40', 'window.scale = 0.250000') +
    $otherSettings | Set-Content -LiteralPath $windowSettings -Encoding ascii
Write-Host "Reset emulator window to (40, 40) at 25% scale: $windowSettings"

if (-not $PrepareOnly) {
    # A cold boot applies host audio routing reliably; Quick Boot can restore
    # an older microphone state even when the flag is present.
    $emulatorProcess = Start-Process -FilePath $emulator -ArgumentList @('-avd', $AvdName, '-allow-host-audio', '-no-snapshot-load') -WindowStyle Normal -PassThru
    $windowCode = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class EmulatorWindowFix {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
    public delegate bool WindowCallback(IntPtr handle, IntPtr data);
    [DllImport("user32.dll")] public static extern bool EnumWindows(WindowCallback callback, IntPtr data);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr handle, StringBuilder text, int length);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr handle);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr handle, int command);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr handle, int x, int y, int width, int height, bool repaint);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr handle, out Rect bounds);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr handle);
    public static IntPtr Find() {
        IntPtr match = IntPtr.Zero;
        EnumWindows((handle, data) => {
            if (!IsWindowVisible(handle)) return true;
            var title = new StringBuilder(256);
            GetWindowText(handle, title, title.Capacity);
            if (title.ToString().StartsWith("Android Emulator - ", StringComparison.Ordinal)) {
                match = handle;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return match;
    }
}
'@
    if (-not ('EmulatorWindowFix' -as [type])) { Add-Type -TypeDefinition $windowCode }
    Add-Type -AssemblyName System.Windows.Forms
    $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $width = [Math]::Min(390, $area.Width - 80)
    $height = [Math]::Min(610, $area.Height - 80)
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        if ($emulatorProcess.HasExited) {
            throw "The emulator exited with code $($emulatorProcess.ExitCode) before its window opened."
        }
        $window = [EmulatorWindowFix]::Find()
        if ($window -ne [IntPtr]::Zero) {
            [EmulatorWindowFix]::ShowWindow($window, 9) | Out-Null
            $moved = [EmulatorWindowFix]::MoveWindow($window, $area.Left + 40,
                $area.Top + 40, $width, $height, $true)
            if (-not $moved) { throw 'Windows refused to move the emulator window.' }
            $bounds = New-Object EmulatorWindowFix+Rect
            [EmulatorWindowFix]::GetWindowRect($window, [ref]$bounds) | Out-Null
            [EmulatorWindowFix]::SetForegroundWindow($window) | Out-Null
            Write-Host "Started $AvdName at ($($bounds.Left), $($bounds.Top)); window $($bounds.Right - $bounds.Left) x $($bounds.Bottom - $bounds.Top)."
            return
        }
        Start-Sleep -Seconds 1
    }
    Write-Warning 'The emulator is running, but its desktop window was not found. Check whether Android Studio embedded it in Running Devices.'
}
