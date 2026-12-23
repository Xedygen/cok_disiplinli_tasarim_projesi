# Flutter + Android emulator setup for the CDTP mobile app (Windows).
# Safe to run again: each step is skipped when already done. Log: mobile\kurulum_log.txt
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$mobile = $PSScriptRoot
Start-Transcript -Path (Join-Path $mobile 'kurulum_log.txt') -Force | Out-Null
function Step($m) { Write-Host "`n==== $m" -ForegroundColor Cyan }
function AddUserPath($dir) {
  $p = [Environment]::GetEnvironmentVariable('Path', 'User')
  if (($p -split ';') -notcontains $dir) { [Environment]::SetEnvironmentVariable('Path', "$p;$dir", 'User') }
  if (($env:Path -split ';') -notcontains $dir) { $env:Path = "$env:Path;$dir" }
}
function Refresh { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') }

Step 'Git'
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  winget install --id Git.Git -e --silent --accept-source-agreements --accept-package-agreements
  Refresh
}
git --version

Step 'Flutter SDK (C:\src\flutter)'
$flutterDir = 'C:\src\flutter'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  if (-not (Test-Path "$flutterDir\bin\flutter.bat")) {
    New-Item -ItemType Directory -Force C:\src | Out-Null
    git clone --depth 1 -b stable https://github.com/flutter/flutter.git $flutterDir
  }
  AddUserPath "$flutterDir\bin"
}
flutter --version

Step 'Java (Android Studio JBR)'
$jbr = @("$env:ProgramFiles\Android\Android Studio\jbr", "$env:LOCALAPPDATA\Programs\Android Studio\jbr") +
       (Get-ChildItem "$env:USERPROFILE\.jdks" -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName) |
       Where-Object { Test-Path "$_\bin\java.exe" } | Select-Object -First 1
if ($jbr) { $env:JAVA_HOME = $jbr; Write-Host "JAVA_HOME=$jbr" } else { Write-Host 'Java bulunamadi; Android Studio kurulu mu?' -ForegroundColor Red }

Step 'Android SDK'
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
New-Item -ItemType Directory -Force $sdk | Out-Null
[Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'User'); $env:ANDROID_HOME = $sdk
$sm = "$sdk\cmdline-tools\latest\bin\sdkmanager.bat"
if (-not (Test-Path $sm)) {
  $zip = "$env:TEMP\cmdline-tools.zip"
  Invoke-WebRequest 'https://dl.google.com/android/repository/commandlinetools-win-13114758_latest.zip' -OutFile $zip
  Expand-Archive $zip "$env:TEMP\cmdtools" -Force
  New-Item -ItemType Directory -Force "$sdk\cmdline-tools" | Out-Null
  Remove-Item "$sdk\cmdline-tools\latest" -Recurse -Force -ErrorAction SilentlyContinue
  Move-Item "$env:TEMP\cmdtools\cmdline-tools" "$sdk\cmdline-tools\latest"
}
AddUserPath "$sdk\platform-tools"; AddUserPath "$sdk\emulator"
$yes = (1..40 | ForEach-Object { 'y' }) -join "`n"
$yes | & $sm --licenses | Out-Null
$api = 36
& $sm "platform-tools" "emulator" "cmake;3.22.1" "platforms;android-$api" "build-tools;$api.0.0" "system-images;android-$api;google_apis;x86_64"
if (-not (Test-Path "$sdk\system-images\android-$api\google_apis\x86_64")) {
  $api = 35
  & $sm "platforms;android-$api" "build-tools;$api.0.0" "system-images;android-$api;google_apis;x86_64"
}

Step 'Emulator (cdtp_pixel)'
$avd = "$sdk\cmdline-tools\latest\bin\avdmanager.bat"
$avdDir = "$env:USERPROFILE\.android\avd\cdtp_pixel.avd"
if (-not (Test-Path $avdDir)) {
  'no' | & $avd create avd -n cdtp_pixel -k "system-images;android-$api;google_apis;x86_64" -d pixel_7 --force
}
$cfg = "$avdDir\config.ini"
if (Test-Path $cfg) {
  $c = (Get-Content $cfg) | Where-Object { $_ -notmatch '^hw\.camera\.back' -and $_ -notmatch '^hw\.keyboard' -and $_ -notmatch '^hw\.ramSize' }
  ($c + 'hw.camera.back=webcam0' + 'hw.keyboard=yes' + 'hw.ramSize=4096') | Set-Content $cfg
}

Step 'Flutter ayarlari'
flutter config --android-sdk $sdk --no-analytics | Out-Null
$yes | flutter doctor --android-licenses | Out-Null

Step 'Windows Gelistirici Modu (Flutter eklentileri icin gerekli)'
$dev = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
if ($dev -ne 1) {
  Write-Host 'Gelistirici Modu KAPALI. Acilan ayar sayfasinda "Gelistirici Modu"nu acin.' -ForegroundColor Yellow
  Start-Process 'ms-settings:developers'
} else { Write-Host 'Gelistirici Modu acik.' }

Step 'Paketler'
Set-Location $mobile
flutter pub get

Step 'Durum'
flutter doctor
flutter emulators
Write-Host "`nBITTI. Emulatoru acmak icin: flutter emulators --launch cdtp_pixel" -ForegroundColor Green
Stop-Transcript | Out-Null
