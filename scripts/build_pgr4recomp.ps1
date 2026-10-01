<#
.SYNOPSIS
    Automated build script for PGR4-Recomp using Visual Studio, Clang-CL, and Ninja.
#>

[CmdletBinding()]
param(
    [string]$RepoUrl = "https://github.com/beatrixzy/PGR4-Recomp.git",
    [string]$RexglueRepoUrl = "https://github.com/rexglue/rexglue-sdk.git",
    [string]$BuildType = "Release",
    [string]$OutputDir = "",
    [string]$GameDir = "C:\Users\mark\Downloads\Project Gotham Racing 4",
    [switch]$CleanBuild
)

$ErrorActionPreference = "Stop"

if (-not $OutputDir) {
    $OutputDir = "$PSScriptRoot\pgr4recomp"
}

# 1. Locate Visual Studio vswhere.exe
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) {
    Write-Error "vswhere.exe not found. Please ensure Visual Studio 2022 is installed."
    exit 1
}

# 2. Find VS Installation Path
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) {
    Write-Error "Could not find Visual Studio C++ toolset installation."
    exit 1
}

Write-Host "[+] Visual Studio found at: " -NoNewline -ForegroundColor Green
Write-Host $vsPath -ForegroundColor Green

# 3. Add VS LLVM Clang to PATH & Import 64-bit MSVC / Clang Developer Environment
$vsLlvmBin = "$vsPath\VC\Tools\Llvm\x64\bin"
if (Test-Path $vsLlvmBin) {
    Write-Host "[+] Adding Visual Studio LLVM to PATH: $vsLlvmBin" -ForegroundColor Cyan
    $env:PATH = "$vsLlvmBin;$env:PATH"
}

$vcvars = "$vsPath\VC\Auxiliary\Build\vcvars64.bat"
if (Test-Path $vcvars) {
    Write-Host "[+] Initializing 64-bit developer environment..." -ForegroundColor Cyan
    cmd /c "call `"$vcvars`" && set" | ForEach-Object {
        if ($_ -match "^(.*?)=(.*)$") {
            Set-Item -Path "env:\$($matches[1])" -Value $matches[2]
        }
    }
}

# Verify Clang availability
if (-not (Get-Command "clang++" -ErrorAction SilentlyContinue)) {
    Write-Error "clang++ command not found. Please ensure 'C++ Clang Compiler for Windows' is installed via Visual Studio Installer."
    exit 1
}

# 4. Clone or Update PGR4-Recomp Repository & Submodules
if (-not (Test-Path $OutputDir)) {
    Write-Host "[+] Cloning PGR4-Recomp repository recursively..." -ForegroundColor Cyan
    git clone --recursive $RepoUrl $OutputDir
} else {
    Write-Host "[+] Repository directory exists. Updating submodules..." -ForegroundColor Cyan
    Push-Location $OutputDir
    git pull
    git submodule update --init --recursive
    Pop-Location
}

# 5. Handle ReXGlue Dependency & Code Generation
$rexglueCmake = "$OutputDir\generated\rexglue.cmake"

if (-not (Test-Path $rexglueCmake)) {
    Write-Host "[!] generated/rexglue.cmake missing. Starting ReXGlue generation step..." -ForegroundColor Yellow

    if (-not (Test-Path $GameDir)) {
        Write-Host "[-] Default GameDir '$GameDir' not found." -ForegroundColor Yellow
        $GameDir = Read-Host "Enter the path to your extracted PGR4 game folder (containing default.xex)"
    }

    if (-not (Test-Path $GameDir)) {
        Write-Error "Provided GameDir '$GameDir' does not exist."
        exit 1
    }

    # Locate existing rexglue executable
    $rexglueExe = Get-Command "rexglue" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Path
    if (-not $rexglueExe) {
        $rexglueExe = "$PSScriptRoot\rexglue.exe"
    }

    if (-not (Test-Path $rexglueExe)) {
        $sdkDir = $null
        if (Test-Path "$OutputDir\third_party\rexglue") { $sdkDir = "$OutputDir\third_party\rexglue" }
        elseif (Test-Path "$OutputDir\third_party\rexglue-sdk") { $sdkDir = "$OutputDir\third_party\rexglue-sdk" }
        elseif (Test-Path "$OutputDir\rexglue") { $sdkDir = "$OutputDir\rexglue" }
        elseif (Test-Path "$PSScriptRoot\rexglue") { $sdkDir = "$PSScriptRoot\rexglue" }

        if (-not $sdkDir -or -not (Test-Path $sdkDir)) {
            $sdkDir = "$OutputDir\third_party\rexglue"
            $tpDir = "$OutputDir\third_party"
            if (-not (Test-Path $tpDir)) {
                New-Item -ItemType Directory -Path $tpDir -Force | Out-Null
            }
            Write-Host "[+] Cloning ReXGlue repository from $RexglueRepoUrl..." -ForegroundColor Cyan
            git clone --recursive $RexglueRepoUrl $sdkDir
        }

        if (-not (Test-Path $sdkDir)) {
            Write-Error "Failed to clone or locate ReXGlue repository at '$sdkDir'."
            exit 1
        }

        Write-Host "[+] Building rexglue executable in '$sdkDir'..." -ForegroundColor Cyan
        
        # Clean stale build folder to reset cached CMake flags
        if (Test-Path "$sdkDir\build") {
            Remove-Item -Path "$sdkDir\build" -Recurse -Force -ErrorAction SilentlyContinue
        }

        Push-Location $sdkDir
        try {
            # Enable SSSE3 CPU extensions required for _mm_shuffle_epi8 intrinsics in memory.cpp
            & cmake -B build -G Ninja `
                -DCMAKE_C_COMPILER=clang `
                -DCMAKE_CXX_COMPILER=clang++ `
                -DCMAKE_C_FLAGS="-mssse3" `
                -DCMAKE_CXX_FLAGS="-mssse3" `
                -DCMAKE_BUILD_TYPE=Release
            
            & cmake --build build --config Release
            
            $builtExe = "$sdkDir\build\rexglue.exe"
            if (-not (Test-Path $builtExe)) {
                $builtExe = "$sdkDir\build\Release\rexglue.exe"
            }

            if (Test-Path $builtExe) {
                Copy-Item -Path $builtExe -Destination "$OutputDir\generated_rexglue.exe" -Force
                $rexglueExe = "$OutputDir\generated_rexglue.exe"
            } else {
                Write-Error "Failed to locate compiled rexglue.exe in build outputs."
                exit 1
            }
        } finally {
            Pop-Location
        }
    }

    # Run generator
    Write-Host "[+] Running ReXGlue generator against '$GameDir'..." -ForegroundColor Cyan
    $genOutputDir = "$OutputDir\generated"
    if (-not (Test-Path $genOutputDir)) {
        New-Item -ItemType Directory -Path $genOutputDir -Force | Out-Null
    }

    & $rexglueExe generate --game-dir $GameDir --output$genOutputDir

    if (-not (Test-Path $rexglueCmake)) {
        Write-Error "ReXGlue code generation failed. generated/rexglue.cmake was not created."
        exit 1
    }

    Write-Host "[+] ReXGlue code generation complete!" -ForegroundColor Green
}

# 6. Clean Build Directory if Requested
$buildDir = "$OutputDir\out"
if ($CleanBuild -and (Test-Path$buildDir)) {
    Write-Host "[+] Cleaning existing build directory..." -ForegroundColor Yellow
    Remove-Item -Path $buildDir -Recurse -Force
}

Push-Location $OutputDir

try {
    # 7. Map Preset Name dynamically
    $presetName = "win-amd64-" + $BuildType.ToLower()

    Write-Host "[+] Configuring project with CMake preset: $presetName..." -ForegroundColor Cyan

    if (Test-Path "CMakePresets.json") {
        & cmake --preset $presetName
    } else {
        & cmake -B build -G Ninja -DCMAKE_C_COMPILER=clang-cl -DCMAKE_CXX_COMPILER=clang-cl -DCMAKE_BUILD_TYPE=$BuildType
    }

    if ($LASTEXITCODE -ne 0) {
        throw "CMake configuration failed with exit code $LASTEXITCODE."
    }

    # 8. Build Target
    Write-Host "[+] Compiling PGR4-Recomp..." -ForegroundColor Cyan

    if (Test-Path "CMakePresets.json") {
        & cmake --build --preset $presetName
    } else {
        & cmake --build build --config $BuildType
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Build failed with exit code $LASTEXITCODE."
    }

    Write-Host ""
    Write-Host "[+] Build completed successfully!" -ForegroundColor Green
}
finally {
    Pop-Location
}
