# Register Kinto (macOS-style shortcuts) as an elevated logon task.
#
# Kinto's installer drops kinto-start.vbs in the Startup folder, which launches
# AutoHotkey via "runas" and triggers a UAC prompt at every logon. If that
# prompt is missed or dismissed, Kinto silently never starts. A scheduled task
# with RunLevel Highest starts elevated with no prompt and restarts on failure.
#
# Usage:
#   .\kinto_task.ps1          Register the task (requires Administrator)
#   .\kinto_task.ps1 -Check   Verify the setup (no Administrator needed)
# Can also be dot-sourced for Register-KintoTask / Test-KintoInstalled / Test-KintoSetup.

param([switch]$Check)

$KINTO_TASK_NAME = "Kinto"
$KINTO_AHK_EXE = "C:\Program Files\AutoHotkey\AutoHotkey.exe"
$KINTO_SCRIPT = Join-Path $env:USERPROFILE ".kinto\kinto.ahk"

function Test-KintoInstalled {
    return (Test-Path $KINTO_AHK_EXE) -and (Test-Path $KINTO_SCRIPT)
}

# Keyboard type Kinto was configured with (win/mac/chrome/ibm). Kinto's tray menu
# keeps it up to date in ~\.kinto\kinto-start.vbs; it only drives the tray checkmark.
function Get-KintoKeyboardType {
    $vbs = Join-Path $env:USERPROFILE ".kinto\kinto-start.vbs"
    if ((Test-Path $vbs) -and ((Get-Content $vbs -Raw) -match 'kinto\.ahk"" (\w+)')) {
        return $Matches[1]
    }
    return "win"
}

# Kinto maps Cmd+K in terminals to typing "clear && printf '\e[3J'", a bash
# command that errors in Windows PowerShell 5.1 and cmd. Windows Terminal runs
# all of those, so there send its built-in Clear Buffer shortcut (Ctrl+Shift+K,
# a Windows Terminal default) instead, which works whatever shell is running.
$KINTO_CLEAR_ORIGINAL = "        ^k::Send clear && printf '\e[3J'{Enter}"
$KINTO_CLEAR_PATCHED = @"
        ^k::  ; patched by dev-machine-setup: Windows Terminal Clear Buffer
            if WinActive("ahk_exe WindowsTerminal.exe")
                Send ^+k
            else
                Send clear && printf '\e[3J'{Enter}
            return
"@ -replace "`r?`n", "`r`n"

function Test-KintoTerminalClearPatched {
    return (Test-Path $KINTO_SCRIPT) -and ([IO.File]::ReadAllText($KINTO_SCRIPT, [Text.Encoding]::GetEncoding(28591)).Contains($KINTO_CLEAR_PATCHED))
}

# Returns $true if kinto.ahk is patched (now or already). Kinto must be restarted
# to pick up a change; Register-KintoTask does that.
function Set-KintoTerminalClear {
    # kinto.ahk has no BOM and non-ASCII bytes (AutoHotkey v1 reads it as ANSI);
    # Latin-1 maps bytes 1:1, so every byte outside the replaced line is kept.
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $text = [IO.File]::ReadAllText($KINTO_SCRIPT, $latin1)
    if ($text.Contains($KINTO_CLEAR_PATCHED)) { return $true }
    $index = $text.IndexOf($KINTO_CLEAR_ORIGINAL + "`r`n")
    if ($index -lt 0 -or $text.IndexOf($KINTO_CLEAR_ORIGINAL + "`r`n", $index + 1) -ge 0) {
        Write-Host "WARNING: Kinto's Cmd+K terminal line not found exactly once; leaving kinto.ahk unchanged" -ForegroundColor Yellow
        return $false
    }
    Copy-Item $KINTO_SCRIPT "$KINTO_SCRIPT.bak" -Force
    $text = $text.Remove($index, $KINTO_CLEAR_ORIGINAL.Length).Insert($index, $KINTO_CLEAR_PATCHED)
    [IO.File]::WriteAllText($KINTO_SCRIPT, $text, $latin1)
    Write-Host "Patched Kinto Cmd+K to use Windows Terminal's Clear Buffer (backup: $KINTO_SCRIPT.bak)" -ForegroundColor Green
    return $true
}

function Register-KintoTask {
    $startupVbs = Join-Path ([Environment]::GetFolderPath("Startup")) "kinto-start.vbs"

    if (-not (Test-KintoInstalled)) {
        Write-Host "ERROR: Kinto or AutoHotkey v1 not found ($KINTO_AHK_EXE, $KINTO_SCRIPT)" -ForegroundColor Red
        return $false
    }

    # Apply config tweaks before (re)starting Kinto so it loads them; not fatal
    $null = Set-KintoTerminalClear

    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute $KINTO_AHK_EXE -Argument "`"$KINTO_SCRIPT`" $(Get-KintoKeyboardType)" -WorkingDirectory (Split-Path $KINTO_SCRIPT)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    # Priority 4 = normal. The task default (7) also lowers I/O and memory
    # priority, which delays Kinto loading by anywhere from seconds to over a minute.
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) `
        -MultipleInstances IgnoreNew -Priority 4

    Register-ScheduledTask -TaskName $KINTO_TASK_NAME -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description "Kinto macOS-style keyboard shortcuts (AutoHotkey)" -Force | Out-Null
    Write-Host "Registered scheduled task '$KINTO_TASK_NAME' (runs elevated at logon)" -ForegroundColor Green

    # The task replaces the UAC-prompting Startup folder launcher
    if (Test-Path $startupVbs) {
        Remove-Item $startupVbs -Force
        Write-Host "Removed Startup folder launcher: $startupVbs" -ForegroundColor Green
    }

    # Swap any running (possibly non-elevated) instance for the elevated one. Stop
    # the task itself and wait for it to settle first: with MultipleInstances
    # IgnoreNew, starting it while a previous instance still counts as running is
    # silently refused and nothing starts.
    Stop-ScheduledTask -TaskName $KINTO_TASK_NAME -ErrorAction SilentlyContinue
    Get-KintoProcess | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    for ($i = 0; $i -lt 20 -and (Get-ScheduledTask -TaskName $KINTO_TASK_NAME).State -eq 'Running'; $i++) {
        Start-Sleep -Milliseconds 500
    }
    Start-ScheduledTask -TaskName $KINTO_TASK_NAME

    # Confirm it actually came up rather than assuming. Neither task state nor the
    # process existing is proof: processes started by the task can sit for seconds
    # before running at all. A loaded script has AutoHotkey's main window.
    Write-Host "Waiting for Kinto to load..." -ForegroundColor Cyan
    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-KintoLoaded) {
            Start-Sleep -Seconds 2
            if (Test-KintoLoaded) {
                Write-Host "Kinto is running" -ForegroundColor Green
                return $true
            }
            break
        }
    }
    $result = (Get-ScheduledTaskInfo -TaskName $KINTO_TASK_NAME).LastTaskResult
    Write-Host "ERROR: Kinto task registered but Kinto did not stay running (last task result: $result)" -ForegroundColor Red
    return $false
}

# Running Kinto AutoHotkey process(es). Command lines of elevated processes are
# only visible from an elevated shell, so this is reliable only when elevated.
function Get-KintoProcess {
    Get-CimInstance Win32_Process -Filter "Name='$(Split-Path $KINTO_AHK_EXE -Leaf)'" |
        Where-Object { $_.ExecutablePath -eq $KINTO_AHK_EXE -and $_.CommandLine -match 'kinto\.ahk' }
}

# True when the Kinto script is loaded: AutoHotkey gives each running script a
# hidden main window (class "AutoHotkey") titled "<script path> - AutoHotkey v...".
# Window titles are readable across elevation, so this works without Administrator.
function Test-KintoLoaded {
    if (-not ('KintoWindows' -as [type])) {
        Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class KintoWindows {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    public static List<string> AutoHotkeyTitles() {
        var titles = new List<string>();
        EnumWindows((h, l) => {
            var c = new StringBuilder(64); GetClassName(h, c, 64);
            if (c.ToString() == "AutoHotkey") { var t = new StringBuilder(1024); GetWindowText(h, t, 1024); titles.Add(t.ToString()); }
            return true;
        }, IntPtr.Zero);
        return titles;
    }
}
"@
    }
    $prefix = "$KINTO_SCRIPT - AutoHotkey"
    return [bool]([KintoWindows]::AutoHotkeyTitles() | Where-Object { $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
}

# Read-only health check; works without Administrator.
function Test-KintoSetup {
    $ok = $true
    function Report([bool]$pass, [string]$msg) {
        if ($pass) { Write-Host "  [OK]   $msg" -ForegroundColor Green }
        else { Write-Host "  [FAIL] $msg" -ForegroundColor Red }
        return $pass
    }

    $ok = (Report (Test-Path $KINTO_AHK_EXE) "AutoHotkey v1 installed ($KINTO_AHK_EXE)") -and $ok
    $ok = (Report (Test-Path $KINTO_SCRIPT) "Kinto script present ($KINTO_SCRIPT)") -and $ok
    $ok = (Report (Test-KintoTerminalClearPatched) "Cmd+K in Windows Terminal uses Clear Buffer (works in any shell)") -and $ok

    $task = Get-ScheduledTask -TaskName $KINTO_TASK_NAME -ErrorAction SilentlyContinue
    $ok = (Report ([bool]$task) "Scheduled task '$KINTO_TASK_NAME' exists") -and $ok
    if ($task) {
        $ok = (Report ($task.State -ne 'Disabled') "Task is enabled") -and $ok
        $ok = (Report ($task.Principal.RunLevel -eq 'Highest') "Task runs elevated (works in admin windows too)") -and $ok
        $ok = (Report ($task.Settings.Priority -le 4) "Task runs at normal priority (priority $($task.Settings.Priority); 7 delays loading)") -and $ok
    }
    $ok = (Report (Test-KintoLoaded) "Kinto is running now (script loaded in AutoHotkey)") -and $ok

    $startupVbs = Join-Path ([Environment]::GetFolderPath("Startup")) "kinto-start.vbs"
    $ok = (Report (-not (Test-Path $startupVbs)) "No UAC-prompting Startup launcher ($startupVbs)") -and $ok

    if (-not $ok) {
        Write-Host "  Fix: run '$PSCommandPath' from an elevated PowerShell" -ForegroundColor Yellow
    }
    return $ok
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($Check) {
        if (-not (Test-KintoSetup)) { exit 1 }
        exit 0
    }
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host "ERROR: Run this script from an elevated (Administrator) PowerShell" -ForegroundColor Red
        exit 1
    }
    if (-not (Register-KintoTask)) { exit 1 }
}
