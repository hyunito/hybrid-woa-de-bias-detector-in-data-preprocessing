[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$pythonVersion = "3.13.13"
$repositoryRoot = $PSScriptRoot
$requirementsFile = Join-Path $repositoryRoot "requirements.txt"
$frontendDirectory = Join-Path $repositoryRoot "frontend"
$frontendBuild = Join-Path $repositoryRoot "frontend\dist"
$iconSource = Join-Path $frontendDirectory "public\icons\proba-icon.ico"
$legacyIconSource = Join-Path $frontendBuild "icons\proba-icon.ico"
$backendSource = Join-Path $repositoryRoot "backend"
$launcherSource = Join-Path $repositoryRoot "launcher.py"
$outputRoot = Join-Path $repositoryRoot "portable-build"
$appRoot = Join-Path $outputRoot "PROBA-Portable"
$pythonUrl = "https://www.python.org/ftp/python/$pythonVersion/python-$pythonVersion-embed-amd64.zip"

if (-not (Test-Path -LiteralPath $requirementsFile -PathType Leaf)) {
    throw "requirements.txt was not found at $requirementsFile"
}
if (-not (Test-Path -LiteralPath (Join-Path $backendSource "server.py") -PathType Leaf)) {
    throw "Backend server.py was not found at $backendSource"
}
if (-not (Test-Path -LiteralPath $iconSource -PathType Leaf)) {
    if (Test-Path -LiteralPath $legacyIconSource -PathType Leaf) {
        $iconSource = $legacyIconSource
    }
    else {
        throw "PROBA icon not found. Copy proba-icon.ico to $iconSource before building."
    }
}
if (-not (Test-Path -LiteralPath $launcherSource -PathType Leaf)) {
    throw "Launcher source was not found at $launcherSource"
}
if (Test-Path -LiteralPath $appRoot) {
    throw "Output already exists at $appRoot. Preserve any data you need, then move or remove that specific folder before rebuilding."
}

$pythonCommand = Get-Command python -ErrorAction Stop
$pythonExe = $pythonCommand.Source
if (-not $pythonExe) {
    throw "Could not resolve the Python executable from the 'python' command."
}

$pythonProbe = "import struct, sys; print('.'.join(map(str, sys.version_info[:3])) + '|' + str(struct.calcsize('P') * 8))"
$hostPython = (& $pythonExe -c $pythonProbe | Out-String).Trim()
if ($LASTEXITCODE -ne 0) {
    throw "Could not inspect the Python interpreter at $pythonExe"
}
if ($hostPython -ne "$pythonVersion|64") {
    throw "Expected 64-bit Python $pythonVersion, but found '$hostPython'."
}

$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("proba-portable-" + [guid]::NewGuid().ToString("N"))
$runtimeArchive = Join-Path $temporaryRoot "python-embed.zip"
$iconForBuild = Join-Path $temporaryRoot "proba.ico"
$runtimeRoot = Join-Path $appRoot "runtime"
$sitePackages = Join-Path $runtimeRoot "Lib\site-packages"
$appCreated = $false

try {
    New-Item -ItemType Directory -Path $temporaryRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $appRoot -Force | Out-Null
    $appCreated = $true

    Copy-Item -LiteralPath $iconSource -Destination $iconForBuild
    $iconBytes = [System.IO.File]::ReadAllBytes($iconForBuild)
    if (
        $iconBytes.Length -lt 6 -or
        $iconBytes[0] -ne 0 -or
        $iconBytes[1] -ne 0 -or
        $iconBytes[2] -ne 1 -or
        $iconBytes[3] -ne 0 -or
        (($iconBytes[4] -bor ($iconBytes[5] -shl 8)) -lt 1)
    ) {
        throw "The PROBA icon is not a valid .ico file: $iconSource"
    }

    if ($iconSource -eq $legacyIconSource) {
        $durableIconDirectory = Split-Path -Parent (Join-Path $frontendDirectory "public\icons\proba-icon.ico")
        New-Item -ItemType Directory -Path $durableIconDirectory -Force | Out-Null
        Copy-Item -LiteralPath $iconForBuild -Destination (Join-Path $durableIconDirectory "proba-icon.ico")
        Write-Host "Saved the icon under frontend\public\icons so frontend builds preserve it."
    }

    $npmCommand = Get-Command npm.cmd -ErrorAction Stop
    Write-Host "Building the frontend..."
    Push-Location $frontendDirectory
    try {
        & $npmCommand.Source run build
        if ($LASTEXITCODE -ne 0) {
            throw "Frontend build failed. Ensure frontend dependencies are installed with 'npm ci'."
        }
    }
    finally {
        Pop-Location
    }
    if (-not (Test-Path -LiteralPath (Join-Path $frontendBuild "index.html") -PathType Leaf)) {
        throw "Frontend build completed without producing frontend\dist\index.html."
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Write-Host "Downloading Python $pythonVersion (64-bit)..."
    Invoke-WebRequest -Uri $pythonUrl -OutFile $runtimeArchive -UseBasicParsing

    New-Item -ItemType Directory -Path $runtimeRoot -Force | Out-Null
    Expand-Archive -LiteralPath $runtimeArchive -DestinationPath $runtimeRoot
    New-Item -ItemType Directory -Path $sitePackages -Force | Out-Null

    Write-Host "Installing application dependencies into the bundled runtime..."
    & $pythonExe -m pip install `
        --disable-pip-version-check `
        --ignore-installed `
        --no-warn-script-location `
        --target $sitePackages `
        -r $requirementsFile
    if ($LASTEXITCODE -ne 0) {
        throw "Installing requirements.txt into the bundled runtime failed."
    }

    $pythonPathFile = Join-Path $runtimeRoot "python313._pth"
    if (-not (Test-Path -LiteralPath $pythonPathFile -PathType Leaf)) {
        throw "The embedded Python path file was not found at $pythonPathFile"
    }
    @(
        "python313.zip"
        "."
        "Lib\site-packages"
        "..\backend"
        "..\backend\pipeline"
        "import site"
    ) | Set-Content -LiteralPath $pythonPathFile -Encoding Ascii

    $bundledPython = Join-Path $runtimeRoot "python.exe"
    $importCheck = "import fastapi, uvicorn, websockets, multipart, pydantic, pandas, numpy, psycopg2, dotenv, starlette; print('Bundled dependencies import successfully.')"
    & $bundledPython -c $importCheck
    if ($LASTEXITCODE -ne 0) {
        throw "The bundled Python runtime failed its dependency import check."
    }

    $backendDestination = Join-Path $appRoot "backend"
    New-Item -ItemType Directory -Path $backendDestination -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $backendSource "config.py") -Destination $backendDestination
    Copy-Item -LiteralPath (Join-Path $backendSource "server.py") -Destination $backendDestination
    foreach ($directory in @("engine", "pipeline", "routers")) {
        Copy-Item -LiteralPath (Join-Path $backendSource $directory) -Destination $backendDestination -Recurse
    }
    New-Item -ItemType Directory -Path (Join-Path $backendDestination "storage\audits") -Force | Out-Null

    $frontendDestination = Join-Path $appRoot "frontend\dist"
    New-Item -ItemType Directory -Path $frontendDestination -Force | Out-Null
    Copy-Item -Path (Join-Path $frontendBuild "*") -Destination $frontendDestination -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $repositoryRoot "run.py") -Destination $appRoot
    Copy-Item -LiteralPath $requirementsFile -Destination $appRoot
    foreach ($file in @("README.md", "LICENSE")) {
        $sourceFile = Join-Path $repositoryRoot $file
        if (Test-Path -LiteralPath $sourceFile -PathType Leaf) {
            Copy-Item -LiteralPath $sourceFile -Destination $appRoot
        }
    }

    & $bundledPython -c "import config, server; print('Bundled backend imports successfully.')"
    if ($LASTEXITCODE -ne 0) {
        throw "The bundled Python runtime could not import the backend."
    }

    $launcherEnvironment = Join-Path $temporaryRoot "launcher-build-env"
    Write-Host "Preparing the Windows EXE launcher build..."
    & $pythonExe -m venv $launcherEnvironment
    if ($LASTEXITCODE -ne 0) {
        throw "Could not create the temporary launcher build environment."
    }

    $launcherPython = Join-Path $launcherEnvironment "Scripts\python.exe"
    & $launcherPython -m pip install --disable-pip-version-check pyinstaller
    if ($LASTEXITCODE -ne 0) {
        throw "Installing PyInstaller into the temporary build environment failed."
    }

    & $launcherPython -m PyInstaller `
        --noconfirm `
        --clean `
        --onefile `
        --windowed `
        --icon $iconForBuild `
        --name PROBA `
        --distpath $appRoot `
        --workpath (Join-Path $temporaryRoot "pyinstaller-work") `
        --specpath (Join-Path $temporaryRoot "pyinstaller-spec") `
        $launcherSource
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $appRoot "PROBA.exe") -PathType Leaf)) {
        throw "Building PROBA.exe failed."
    }

    @(
        "@echo off"
        "setlocal"
        "start `"PROBA`" `"%~dp0PROBA.exe`""
    ) | Set-Content -LiteralPath (Join-Path $appRoot "Start PROBA.bat") -Encoding Ascii

    Write-Host ""
    Write-Host "Portable app created at: $appRoot"
    Write-Host "Launch it with 'PROBA.exe' or 'Start PROBA.bat'."
}
catch {
    if ($appCreated -and (Test-Path -LiteralPath $appRoot)) {
        Remove-Item -LiteralPath $appRoot -Recurse -Force
    }
    throw
}
finally {
    if (Test-Path -LiteralPath $temporaryRoot) {
        Remove-Item -LiteralPath $temporaryRoot -Recurse -Force
    }
}