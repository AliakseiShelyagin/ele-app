# Windows (PowerShell) version of build.sh: builds/runs the app with the server URL and
# client key from .env (this folder) compiled in (as --dart-define, never stored in config files).
#   .\build.ps1 run -d chrome        flutter run in Chrome
#   .\build.ps1 run -d windows       native Windows app (needs Developer Mode + VS C++ workload)
#   .\build.ps1 web | apk | windows  release build
# If scripts are blocked: powershell -ExecutionPolicy Bypass -File .\build.ps1 run -d chrome
param(
    [string]$Target = "web",
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest = @()
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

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
if (-not $key) { Write-Warning "ELE_CLIENT_KEY not set - enter it in the app's Settings" }

$flutter = if ($env:FLUTTER) { $env:FLUTTER }
           elseif (Get-Command flutter -ErrorAction SilentlyContinue) { "flutter" }
           else { "C:\src\flutter\bin\flutter.bat" }
$defines = @("--dart-define=ELE_CLIENT_KEY=$key", "--dart-define=ELE_SERVER_URL=$url")

switch ($Target) {
    "run" { & $flutter run @defines @Rest }
    "apk" { & $flutter build apk --release @defines @Rest }
    default { & $flutter build $Target --release @defines @Rest }
}
exit $LASTEXITCODE
