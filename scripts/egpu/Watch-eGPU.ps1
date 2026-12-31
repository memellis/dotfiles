param(
    [string]$ManageScript = "C:\Users\melli\MyDevelop\scripts\Manage-eGPU.ps1",
    [int]$PollSeconds = 2,
    [int]$ConnectDelaySeconds = 3,
    [int]$DisconnectDelaySeconds = 3
)

$wasActive = $false

while ($true) {
    $gpu = Get-PnpDevice -FriendlyName "*RTX 4070 SUPER*" -ErrorAction SilentlyContinue
    $isActive = ($null -ne $gpu) -and ($gpu.Status -eq "OK")

    if ($isActive -and (-not $wasActive)) {
        Start-Sleep -Seconds $ConnectDelaySeconds
        powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $ManageScript -Action Connect
    }
    elseif ((-not $isActive) -and $wasActive) {
        Start-Sleep -Seconds $DisconnectDelaySeconds
        powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $ManageScript -Action Disconnect
    }

    $wasActive = $isActive
    Start-Sleep -Seconds $PollSeconds
}