#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SRC_DIR="$REPO_ROOT/scripts/egpu"

PS_DEFAULT="/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
if command -v powershell.exe >/dev/null 2>&1; then
    PS_EXE="$(command -v powershell.exe)"
elif [[ -x "$PS_DEFAULT" ]]; then
    PS_EXE="$PS_DEFAULT"
else
    echo "Error: powershell.exe not found; check WSL Windows interop." >&2
    exit 1
fi

# Resolve Windows %USERPROFILE% and Desktop path from WSL
WIN_USERPROFILE_WIN="$("$PS_EXE" -NoProfile -Command '[Environment]::GetFolderPath("UserProfile")' | tr -d '\r')"
WIN_DESKTOP_WIN="$("$PS_EXE" -NoProfile -Command '[Environment]::GetFolderPath("Desktop")' | tr -d '\r')"

if [[ -z "$WIN_USERPROFILE_WIN" || -z "$WIN_DESKTOP_WIN" ]]; then
    echo "Error: Could not determine Windows UserProfile or Desktop path." >&2
    exit 1
fi

WIN_USERPROFILE_WSL="$(wslpath -u "$WIN_USERPROFILE_WIN")"
WIN_DESKTOP_WSL="$(wslpath -u "$WIN_DESKTOP_WIN")"

DEST_DIR_WSL="$WIN_USERPROFILE_WSL/MyDevelop/scripts"
DEST_DIR_WIN="$(wslpath -w "$DEST_DIR_WSL")"

echo "PowerShell  : $PS_EXE"
echo "Source      : $SRC_DIR"
echo "Destination : $DEST_DIR_WIN"
echo "Desktop     : $WIN_DESKTOP_WIN"

mkdir -p "$DEST_DIR_WSL"

copied=0
for ps1 in "$SRC_DIR"/*.ps1; do
    [[ -e "$ps1" ]] || continue
    cp -f "$ps1" "$DEST_DIR_WSL/"
    echo "Installed   : $(basename "$ps1")"
    copied=$((copied + 1))
done

if [[ "$copied" -eq 0 ]]; then
    echo "Error: No .ps1 files found in $SRC_DIR" >&2
    exit 1
fi

create_shortcut() {
    local link_name="$1"
    local target_ps1="$2"
    local args="$3"
    local description="$4"

    local target_win="$DEST_DIR_WIN\\$target_ps1"
    local shortcut_win="$WIN_DESKTOP_WIN\\$link_name.lnk"

    "$PS_EXE" -NoProfile -ExecutionPolicy Bypass -Command "
        \$ws = New-Object -ComObject WScript.Shell;
        \$sc = \$ws.CreateShortcut('$shortcut_win');
        \$sc.TargetPath = 'powershell.exe';
        \$sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -File \"$target_win\" $args';
        \$sc.WorkingDirectory = '$DEST_DIR_WIN';
        \$sc.Description = '$description';
        \$sc.Save()
    " >/dev/null
    echo "Shortcut    : $link_name.lnk"
}

create_shortcut "eGPU Connect"          "Manage-eGPU.ps1"              "-Action Connect"    "Connect eGPU and switch to LG CX48"
create_shortcut "eGPU Disconnect"       "Manage-eGPU.ps1"              "-Action Disconnect" "Disconnect eGPU and restore internal display"
create_shortcut "Register eGPU Watcher" "Register-eGPUWatcherTask.ps1" ""                   "Register AtLogon eGPU watcher task"

echo "Done."
