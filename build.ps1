# Windows (PowerShell) version of build.sh: builds/runs the app with the server URL and
# client key from .env (this folder) compiled in (as --dart-define, never stored in config files),
# then copies the result into ..\release (override with $env:RELEASE_DIR).
#   .\build.ps1 run -d chrome        flutter run in Chrome
#   .\build.ps1 run -d windows       native Windows app (needs Developer Mode + VS C++ workload)
#   .\build.ps1 web | apk | windows  release build + copy into the release folder
#   .\build.ps1 --release [apk,windows,linux] [--version X.Y.Z] [--allow-dirty]
#                                    a release (version bump, builds into ..\release, commit + tag v<version>
#                                    in the main repo);
#                                    runs build.sh with the bash of Git for Windows, see build.sh
# Release names: ele-app-v<version>.apk, ele-app-v<version>-windows-x64.zip, ele-app-v<version>-web.zip
# (version from pubspec.yaml). Linux builds need WSL with Flutter (build.sh --release does that).
# If scripts are blocked: powershell -ExecutionPolicy Bypass -File .\build.ps1 run -d chrome
# Arguments are read from $args (no param block): "-d" would otherwise be taken as -Debug.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$all = @(foreach ($a in $args) { $a })  # "apk,windows" arrives as an array in a PowerShell session
$Target = if ($all.Count -gt 0) { [string]$all[0] } else { "web" }
$Rest = if ($all.Count -gt 1) { [string[]]$all[1..($all.Count - 1)] } else { @() }

if ($Target -eq "--release") {
    # the release logic (version bump, WSL Linux build, git commit) lives in build.sh only
    $git = Get-Command git -ErrorAction SilentlyContinue
    # git.exe is in <Git>\cmd or <Git>\mingw64\bin; bash.exe in <Git>\bin
    $bash = ""
    if ($git) {
        $d = Split-Path $git.Source
        for ($n = 0; $n -lt 3 -and $d; $n++) {
            if (Test-Path (Join-Path $d "bin\bash.exe")) { $bash = Join-Path $d "bin\bash.exe"; break }
            $d = Split-Path $d
        }
    }
    if (-not $bash) { throw "Git for Windows (bash.exe) is needed for --release" }
    $fwd = New-Object System.Collections.Generic.List[string]
    $fwd.Add("--release")
    $i = 0
    $plat = @()
    while ($i -lt $Rest.Count -and -not $Rest[$i].StartsWith("--")) { $plat += $Rest[$i]; $i++ }
    if ($plat.Count -gt 0) { $fwd.Add(($plat -join ",")) }
    for (; $i -lt $Rest.Count; $i++) { $fwd.Add($Rest[$i]) }
    & $bash ./build.sh @fwd
    exit $LASTEXITCODE
}

$envFile = if ($env:ENV_FILE) { $env:ENV_FILE } else { Join-Path $PSScriptRoot ".env" }
function Get-EnvValue([string]$name) {
    if (Test-Path $envFile) {
        $line = Get-Content $envFile | Where-Object { $_ -match "^$name=" } | Select-Object -Last 1
        if ($line) { return ($line -replace "^$name=", "").Trim().Trim('"').Trim("'") }
    }
    return ""
}

$key = if ($env:ELE_CLIENT_KEY) { $env:ELE_CLIENT_KEY } else { Get-EnvValue "ELE_CLIENT_KEY" }
$url = if ($env:ELE_SERVER_URL) { $env:ELE_SERVER_URL } else { Get-EnvValue "ELE_SERVER_URL" }
if (-not $key) { Write-Warning "ELE_CLIENT_KEY not set - the placeholder from assets/config.json is used; enter the real key in the app's Settings" }

$flutter = if ($env:FLUTTER) { $env:FLUTTER }
           elseif (Get-Command flutter -ErrorAction SilentlyContinue) { "flutter" }
           else { "C:\src\flutter\bin\flutter.bat" }
$defines = @("--dart-define=ELE_CLIENT_KEY=$key", "--dart-define=ELE_SERVER_URL=$url")

$releaseDir = if ($env:RELEASE_DIR) { $env:RELEASE_DIR } else { Join-Path $PSScriptRoot "..\release" }
$version = (Select-String -Path (Join-Path $PSScriptRoot "pubspec.yaml") -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value
$name = "ele-app-v$version"

function Compress-Folder([string]$src, [string]$zip, [string]$inner) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    Copy-Item $src (Join-Path $tmp $inner) -Recurse
    if (Test-Path $zip) { Remove-Item $zip }
    Compress-Archive -Path (Join-Path $tmp $inner) -DestinationPath $zip
    Remove-Item $tmp -Recurse -Force
    Write-Host "release: $zip"
}

function Publish([string]$what) {
    New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
    switch ($what) {
        "apk" {
            $out = Join-Path $releaseDir "$name.apk"
            Copy-Item "build\app\outputs\flutter-apk\app-release.apk" $out -Force
            Write-Host "release: $out"
        }
        "windows" { Compress-Folder "build\windows\x64\runner\Release" (Join-Path $releaseDir "$name-windows-x64.zip") "ele-app" }
        "web" { Compress-Folder "build\web" (Join-Path $releaseDir "$name-web.zip") "ele-app-web" }
        default { Write-Host "(no release copy for $what)" }
    }
}

function Build([string]$what) {
    & $flutter build $what --release @defines @Rest
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Publish $what
}

switch ($Target) {
    "run" { & $flutter run @defines @Rest }
    default { Build $Target }
}
exit $LASTEXITCODE
