<#
.SYNOPSIS
    Creates a Windows Scheduled Task that automatically runs Manage-eGPU.ps1 -Action Connect
    whenever the Razer Core X Chroma is plugged in (Kernel-PnP Event ID 400 or 410).
#>

param(
    [string]$TaskName = "AutoConnect-RazerCore-eGPU",
    [string]$TargetScript = "C:\Users\melli\MyDevelop\scripts\Manage-eGPU.ps1"
)

# Ensure the script is running with Administrator privileges
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Elevation required. Restarting setup script as Administrator..." -ForegroundColor Yellow
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -TaskName `"$TaskName`" -TargetScript `"$TargetScript`"" -Verb RunAs
    exit
}

# Verify the target eGPU management script exists
if (-not (Test-Path -Path $TargetScript)) {
    Write-Host "Error: Could not find '$TargetScript'. Save Manage-eGPU.ps1 there first." -ForegroundColor Red
    exit 1
}

Write-Host "Configuring Scheduled Task '$TaskName'..." -ForegroundColor Cyan

# Build the Event Log trigger for PnP device configuration/start (Event IDs 400 and 410)
$cimTriggerClass = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace "Root/Microsoft/Windows/TaskScheduler:MSFT_TaskEventTrigger"
$trigger = New-CimInstance -CimClass $cimTriggerClass -ClientOnly
$trigger.Enabled = $true
$trigger.Subscription = @"
<QueryList>
  <Query Id="0" Path="Microsoft-Windows-Kernel-PnP/Configuration">
    <Select Path="Microsoft-Windows-Kernel-PnP/Configuration">*[System[(EventID=400 or EventID=410)]]</Select>
  </Query>
</QueryList>
"@

# Action: Launch PowerShell hidden and run Manage-eGPU.ps1 -Action Connect
$action = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$TargetScript`" -Action Connect"

# Principal: Run under the current logged-in user session with Highest privileges
# (Required so DisplaySwitch.exe /external can switch your active desktop monitor)
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal `
    -UserId $currentUser `
    -LogonType Interactive `
    -RunLevel Highest

# Settings: Allow running on battery and prevent multiple overlapping triggers during plug-in
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 2)

# Register (or overwrite) the task
Register-ScheduledTask `
    -TaskName $TaskName `
    -Trigger $trigger `
    -Action $action `
    -Principal $principal `
    -Settings $settings `
    -Force | Out-Null

# Verify registration
$registeredTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($registeredTask) {
    Write-Host "`nSuccess: Scheduled task '$TaskName' is registered and Ready." -ForegroundColor Green
    Write-Host "  Trigger : Microsoft-Windows-Kernel-PnP/Configuration (Event ID 400 / 410)" -ForegroundColor Gray
    Write-Host "  Account : $currentUser (Interactive, Highest Privileges)" -ForegroundColor Gray
    Write-Host "  Target  : $TargetScript -Action Connect" -ForegroundColor Gray
}
else {
    Write-Host "`nError: Failed to register '$TaskName'." -ForegroundColor Red
}