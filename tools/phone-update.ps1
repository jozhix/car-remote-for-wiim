# Saves the phone's app log, then runs the tests, builds the debug app and installs it.
# Settings on the phone are kept. Use -LogsOnly to save the log without building.
# Use -Phone <ip:port> for wireless debugging.
param([switch]$LogsOnly, [string]$Phone)

$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
$package = "dev.wiimauto.player"

$sdk = @($env:ANDROID_HOME, "$env:LOCALAPPDATA\Android\Sdk") |
    Where-Object { $_ -and (Test-Path "$_\platform-tools\adb.exe") } | Select-Object -First 1
if (-not $sdk) { Write-Host "adb.exe not found. Set ANDROID_HOME to the Android SDK folder."; exit 1 }
$adb = "$sdk\platform-tools\adb.exe"

if ($Phone) {
    & $adb connect $Phone
    # Picks this phone for every adb command below, even if another one is connected.
    $env:ANDROID_SERIAL = $Phone
}
$devices = @(& $adb devices | Where-Object { $_ -match "\tdevice$" -and (-not $Phone -or $_.StartsWith("$Phone`t")) })
if ($devices.Count -ne 1) {
    & $adb devices
    Write-Host "Need exactly one phone. Use USB debugging, or -Phone <ip:port> with wireless debugging."
    Write-Host "If a wireless connection fails, pair first: `"$adb`" pair <ip:pairing-port>"
    exit 1
}

# build/ is ignored by git, so logs with network details are never committed.
$logs = "$root\build\phone-logs"
New-Item -ItemType Directory -Force $logs | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Reads each file by name, because quotes for a phone shell do not survive PowerShell and adb.
$listing = @(& $adb exec-out run-as $package ls files 2>&1 | ForEach-Object { "$_".Trim() })
$listing | Out-File "$logs\files-$stamp.txt" -Encoding utf8
& $adb exec-out run-as $package ls -la . files shared_prefs 2>&1 | ForEach-Object { "$_" } |
    Out-File "$logs\files-$stamp.txt" -Encoding utf8 -Append
# The phone may list several names on one line.
$names = @($listing -split "\s+" | Where-Object { $_ -match "^debug-[\d-]+\.log$" } | Sort-Object)
$text = @($names | ForEach-Object { & $adb exec-out run-as $package cat "files/$_" 2>&1 | ForEach-Object { "$_" } })
$text | Out-File "$logs\app-$stamp.log" -Encoding utf8
& $adb shell dumpsys package $package | Select-String "versionName|lastUpdateTime" |
    Out-File "$logs\version-$stamp.txt" -Encoding utf8
if ($names.Count -eq 0 -and -not ("$listing" -match "run-as:|error:|not debuggable|unknown package")) {
    Write-Host "The phone has no log from the last 3 days."
} elseif (-not ($text -match "^\d{4}-\d\d-\d\d ")) {
    Write-Host "Could not read the app log: $(@($text) + $listing | Select-Object -First 1)"
    Write-Host "Stopped before installing, so the log is not lost. Use 'Share debug log' in the app instead."
    exit 1
} else {
    Write-Host "Log saved: $logs\app-$stamp.log ($(@($text).Count) lines)"
}
if ($LogsOnly) { exit 0 }

$jdks = @($env:JAVA_HOME) + @(Get-ChildItem -Directory -ErrorAction SilentlyContinue `
    "$env:ProgramFiles\*\jdk-17*", "$env:ProgramFiles\Android\Android Studio\jbr", "$env:USERPROFILE\.gradle\jdks\*",
    "$env:USERPROFILE\.jdks\*", "$env:LOCALAPPDATA\Programs\*\jdk-17*" | ForEach-Object { $_.FullName })
$jdk = $jdks | Where-Object { $_ -and (Test-Path "$_\bin\javac.exe") } | Select-Object -First 1
if (-not $jdk) { Write-Host "JDK 17 not found. Set JAVA_HOME and run this again."; exit 1 }
$env:JAVA_HOME = $jdk
$env:ANDROID_HOME = $sdk

& .\gradlew.bat testDebugUnitTest assembleDebug 2>&1 | ForEach-Object { "$_" } | Tee-Object "$logs\build-$stamp.txt"
if ($LASTEXITCODE -ne 0) { Write-Host "Build failed. Nothing was installed."; exit 1 }

& $adb install -r app\build\outputs\apk\debug\app-debug.apk
if ($LASTEXITCODE -ne 0) { Write-Host "Install failed. The old app is still on the phone."; exit 1 }
Write-Host "Done. The updated app is on the phone."
