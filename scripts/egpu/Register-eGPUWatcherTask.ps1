<#
.SYNOPSIS
    Creates and starts an AtLogon Scheduled Task that runs Watch-eGPU.ps1
    for the current interactive user session with highest privileges.
#>

param(
    [string]$TaskName = "Watch-RazerCore-eGPU",
    [string]$WatcherScript = "C:\Users\melli\MyDevelop\scripts\Watch-eGPU.ps1"
)

# Self-elevate to Administrator if not already running elevated
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Elevation required. Restarting setup script as Administrator..." -ForegroundColor Yellow
    $scriptToRun = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$scriptToRun`" -TaskName `"$TaskName`" -WatcherScript `"$WatcherScript`"" -Verb RunAs
    exit
}

if (-not (Test-Path -Path $WatcherScript)) {
    Write-Host "Error: Could not find '$WatcherScript'. Save Watch-eGPU.ps1 there first." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit 1
}

Write-Host "Registering AtLogon scheduled task '$TaskName'..." -ForegroundColor Cyan

try {
    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
    $action = New-ScheduledTaskAction `
        -Execute "powershell.exe" `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$WatcherScript`""
    $principal = New-ScheduledTaskPrincipal `
        -UserId $currentUser `
        -LogonType Interactive `
        -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Days 365)

    Register-ScheduledTask `
        -TaskName $TaskName `
        -Trigger $trigger `
        -Action $action `
        -Principal $principal `
        -Settings $settings `
        -Force -ErrorAction Stop | Out-Null

    Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop

    $taskInfo = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($taskInfo) {
        Write-Host "`nSuccess: Scheduled task '$TaskName' is registered and started." -ForegroundColor Green
        Write-Host "  Trigger : AtLogOn ($currentUser)" -ForegroundColor Gray
        Write-Host "  Script  : $WatcherScript" -ForegroundColor Gray
        Write-Host "  State   : $($taskInfo.State)" -ForegroundColor Gray
    }
    else {
        Write-Host "`nError: Task was not found after registration." -ForegroundColor Red
    }
}
catch {
    Write-Host "`nError registering or starting '$TaskName':" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
}

Write-Host ""
Read-Host "Press Enter to close this window"
