# Register Kinto (macOS-style shortcuts) as an elevated logon task.
#
# Kinto's installer drops kinto-start.vbs in the Startup folder, which launches
# AutoHotkey via "runas" and triggers a UAC prompt at every logon. If that
# prompt is missed or dismissed, Kinto silently never starts. A scheduled task
# with RunLevel Highest starts elevated with no prompt and restarts on failure.
#
# Requires Administrator. Can be dot-sourced (Register-KintoTask) or run directly.

$KINTO_TASK_NAME = "Kinto"

function Register-KintoTask {
    $ahkExe = "C:\Program Files\AutoHotkey\AutoHotkey.exe"
    $kintoScript = Join-Path $env:USERPROFILE ".kinto\kinto.ahk"
    $startupVbs = Join-Path ([Environment]::GetFolderPath("Startup")) "kinto-start.vbs"

    if (-not (Test-Path $ahkExe) -or -not (Test-Path $kintoScript)) {
        Write-Host "ERROR: Kinto or AutoHotkey v1 not found ($ahkExe, $kintoScript)" -ForegroundColor Red
        return $false
    }

    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute $ahkExe -Argument "`"$kintoScript`" win" -WorkingDirectory (Split-Path $kintoScript)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) `
        -MultipleInstances IgnoreNew

    Register-ScheduledTask -TaskName $KINTO_TASK_NAME -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description "Kinto macOS-style keyboard shortcuts (AutoHotkey)" -Force | Out-Null
    Write-Host "Registered scheduled task '$KINTO_TASK_NAME' (runs elevated at logon)" -ForegroundColor Green

    # The task replaces the UAC-prompting Startup folder launcher
    if (Test-Path $startupVbs) {
        Remove-Item $startupVbs -Force
        Write-Host "Removed Startup folder launcher: $startupVbs" -ForegroundColor Green
    }

    # Swap any running (possibly non-elevated) instance for the elevated one
    Get-CimInstance Win32_Process -Filter "Name='AutoHotkey.exe'" |
        Where-Object { $_.CommandLine -match 'kinto\.ahk' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Start-ScheduledTask -TaskName $KINTO_TASK_NAME
    return $true
}

if ($MyInvocation.InvocationName -ne '.') {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host "ERROR: Run this script from an elevated (Administrator) PowerShell" -ForegroundColor Red
        exit 1
    }
    if (-not (Register-KintoTask)) { exit 1 }
}
