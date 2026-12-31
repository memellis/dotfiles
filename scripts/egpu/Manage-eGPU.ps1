<#
.SYNOPSIS
    Cleanly disconnects or reconnects an NVIDIA eGPU (RTX 4070 SUPER + NVIDIA High Definition Audio)
    in a Razer Core X Chroma enclosure and switches display output to the LG CX48.

.PARAMETER Action
    Specify 'Disconnect' (default) to close user apps on the eGPU and disable both the GPU and audio controller,
    or 'Connect' to re-enable both NVIDIA devices, wait for driver initialization, and switch to Second screen only.
#>
param(
    [ValidateSet("Disconnect", "Connect")]
    [string]$Action = "Disconnect"
)

# Ensure the script is running with Administrator privileges
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Elevation required. Restarting script as Administrator..." -ForegroundColor Yellow
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Action $Action" -Verb RunAs
    exit
}

# Protected Windows processes that must never be terminated
$protectedProcesses = @(
    "System", "Idle", "csrss", "wininit", "winlogon", "services",
    "lsass", "svchost", "dwm", "explorer", "sihost", "ShellExperienceHost",
    "StartMenuExperienceHost", "SearchHost", "TextInputHost", "ApplicationFrameHost",
    "RuntimeBroker", "taskhostw", "ctfmon", "audiodg", "fontdrvhost",
    "pwsh", "powershell", "WindowsTerminal", "conhost"
)

function Disconnect-eGPU {
    $nvidiaDevices = Get-PnpDevice -FriendlyName "*NVIDIA*" -Status OK -ErrorAction SilentlyContinue
    if (-not $nvidiaDevices) {
        Write-Host "No active NVIDIA GPU or Audio devices found. Already disconnected." -ForegroundColor Yellow
        return
    }

    Write-Host "Scanning for user applications using the RTX 4070 SUPER..." -ForegroundColor Cyan

    # Query GPU Engine performance counters to find active PIDs per GPU LUID
    $gpuCounters = Get-Counter "\GPU Engine(*)\Running Time" -ErrorAction SilentlyContinue
    $nvidiaPids = @()

    if ($gpuCounters) {
        $activeSamples = $gpuCounters.CounterSamples | Where-Object { $_.CookedValue -gt 0 }

        $luidGroups = $activeSamples | ForEach-Object {
            if ($_.InstanceName -match "pid_(\d+)_luid_(0x[0-9a-fA-F]+_0x[0-9a-fA-F]+)") {
                [PSCustomObject]@{
                    PID  = [int]$Matches[1]
                    LUID = $Matches[2]
                }
            }
        } | Group-Object LUID

        # When both Intel iGPU and NVIDIA eGPU are active, target the eGPU LUID
        if ($luidGroups.Count -gt 1) {
            $targetGroup = $luidGroups | Sort-Object Count | Select-Object -First 1
            $nvidiaPids = $targetGroup.Group.PID | Select-Object -Unique
        }
    }

    # Close non-protected user processes holding handles on the RTX 4070 SUPER
    if ($nvidiaPids.Count -gt 0) {
        foreach ($procId in $nvidiaPids) {
            $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
            if ($proc -and ($protectedProcesses -notcontains $proc.ProcessName)) {
                Write-Host "Closing $($proc.ProcessName) (PID: $procId)..." -ForegroundColor Yellow
                Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
            }
        }
        Start-Sleep -Seconds 2
    }
    else {
        Write-Host "No non-system apps detected on the RTX 4070 SUPER." -ForegroundColor Gray
    }

    # Disable both the RTX 4070 SUPER and NVIDIA High Definition Audio controller
    Write-Host "Disabling RTX 4070 SUPER and NVIDIA High Definition Audio..." -ForegroundColor Cyan
    foreach ($dev in $nvidiaDevices) {
        Write-Host "  Disabling: $($dev.FriendlyName)" -ForegroundColor Gray
        $dev | Disable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
    }

    Start-Sleep -Seconds 1

    # Verify both devices are disabled
    $remaining = Get-PnpDevice -FriendlyName "*NVIDIA*" -Status OK -ErrorAction SilentlyContinue
    if (-not $remaining) {
        Write-Host "`nSuccess: Both GPU and Audio controller are disabled." -ForegroundColor Green
        Write-Host "If your laptop lid is closed, open the lid or put Windows to Sleep before unplugging the Thunderbolt cable." -ForegroundColor Green
    }
    else {
        Write-Host "`nWarning: Some NVIDIA devices are still reporting OK:" -ForegroundColor Red
        $remaining | Format-Table FriendlyName, Status -AutoSize
    }
}

function Connect-eGPU {
    $nvidiaDevices = Get-PnpDevice -FriendlyName "*NVIDIA*" -ErrorAction SilentlyContinue
    if (-not $nvidiaDevices) {
        Write-Host "No NVIDIA devices detected on the bus. Ensure the Razer Core X Chroma is powered on and plugged in." -ForegroundColor Red
        return
    }

    Write-Host "Enabling RTX 4070 SUPER and NVIDIA High Definition Audio..." -ForegroundColor Cyan
    foreach ($dev in $nvidiaDevices) {
        Write-Host "  Enabling: $($dev.FriendlyName)" -ForegroundColor Gray
        $dev | Enable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
    }

    # Wait 5 seconds for the NVIDIA display driver and HDMI handshake to finish initializing
    Write-Host "Waiting 5 seconds for NVIDIA driver and HDMI handshake..." -ForegroundColor Cyan
    Start-Sleep -Seconds 5

    # Force Second screen only (LG CX48) so FM7 binds exclusively to the RTX 4070 SUPER
    Write-Host "Switching display output to Second screen only (LG CX48)..." -ForegroundColor Cyan
    Start-Process "DisplaySwitch.exe" -ArgumentList "/external" -Wait

    $statusCheck = Get-PnpDevice -FriendlyName "*NVIDIA*" -ErrorAction SilentlyContinue
    Write-Host "`nCurrent NVIDIA Device Status:" -ForegroundColor Green
    $statusCheck | Format-Table FriendlyName, Status -AutoSize
}

# Execute requested action
switch ($Action) {
    "Disconnect" { Disconnect-eGPU }
    "Connect"    { Connect-eGPU }
}