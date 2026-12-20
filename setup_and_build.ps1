# Meter reader - fejlesztokornyezet telepitese es forditas (Windows, PowerShell 5.1+)
# Futtatas: dupla kattintas a setup_and_build.bat fajlra.
# Ujrafuttathato: ami mar telepitve van, azt kihagyja.

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$ProjectDir = $PSScriptRoot
$ToolsDir   = 'C:\Claude\tools'
$FlutterDir = Join-Path $ToolsDir 'flutter'
$AndroidSdk = Join-Path $ToolsDir 'android-sdk'
$Flutter    = Join-Path $FlutterDir 'bin\flutter.bat'
$CmdlineUrl = 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip'

New-Item -ItemType Directory -Force -Path $ToolsDir | Out-Null
Start-Transcript -Path (Join-Path $ProjectDir 'setup_build.log') -Force | Out-Null

function Step([string]$m) { Write-Host ""; Write-Host "=== $m ===" -ForegroundColor Cyan }
function Info([string]$m) { Write-Host $m -ForegroundColor Gray }
function Warn([string]$m) { Write-Host "FIGYELEM: $m" -ForegroundColor Yellow }

function Has([string]$cmd) { return [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

function Refresh-Path {
    $m = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $u = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$m;$u"
}

function Add-UserPath([string]$dir) {
    $u = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $u) { $u = '' }
    if (($u -split ';') -notcontains $dir) {
        [Environment]::SetEnvironmentVariable('Path', ($u.TrimEnd(';') + ';' + $dir), 'User')
    }
    if (($env:Path -split ';') -notcontains $dir) { $env:Path = "$env:Path;$dir" }
}

function Set-UserEnv([string]$name, [string]$value) {
    [Environment]::SetEnvironmentVariable($name, $value, 'User')
    Set-Item -Path "Env:$name" -Value $value
}

function Exec {
    param([string]$File, [string[]]$Arguments)
    Write-Host "> $File $($Arguments -join ' ')" -ForegroundColor DarkGray
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) { throw "A(z) '$File' parancs hibaval tert vissza (kod: $LASTEXITCODE)." }
}

function Winget-Install([string]$id) {
    if (-not (Has 'winget')) {
        throw "A 'winget' nem talalhato. Telepitsd a 'Alkalmazastelepito' (App Installer) csomagot a Microsoft Store-bol, majd futtasd ujra."
    }
    Exec 'winget' @('install', '--id', $id, '-e', '--source', 'winget',
        '--accept-package-agreements', '--accept-source-agreements')
    Refresh-Path
}

function Find-Jdk {
    $c = Get-ChildItem 'C:\Program Files\Eclipse Adoptium' -Directory -Filter 'jdk-17*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($c) { return $c.FullName }
    return $null
}

try {
    # ------------------------------------------------------------------
    Step '1/8 Windows fejlesztoi mod (Flutter pluginekhez szukseges)'
    $devKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    $dev = (Get-ItemProperty -Path $devKey -Name AllowDevelopmentWithoutDevLicense -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
    if ($dev -ne 1) {
        Info 'Bekapcsolom (rendszergazdai jovahagyas kell)...'
        try {
            Start-Process -FilePath 'reg.exe' -Verb RunAs -Wait -ArgumentList @(
                'add', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock',
                '/t', 'REG_DWORD', '/f', '/v', 'AllowDevelopmentWithoutDevLicense', '/d', '1')
        } catch {
            Warn 'A fejlesztoi mod bekapcsolasa nem sikerult. Kapcsold be kezzel: Beallitasok > Adatvedelem es biztonsag > Fejlesztoknek.'
        }
    } else { Info 'Mar be van kapcsolva.' }

    # ------------------------------------------------------------------
    Step '2/8 Git'
    if (-not (Has 'git')) {
        Winget-Install 'Git.Git'
        if (-not (Has 'git')) { Add-UserPath 'C:\Program Files\Git\cmd' }
    }
    if (-not (Has 'git')) { throw 'A Git telepitese utan sem talalhato. Nyiss uj terminalt es futtasd ujra a scriptet.' }
    Info (& git --version)

    # ------------------------------------------------------------------
    Step '3/8 JDK 17 (Temurin)'
    $jdk = Find-Jdk
    if (-not $jdk) {
        Winget-Install 'EclipseAdoptium.Temurin.17.JDK'
        $jdk = Find-Jdk
    }
    if (-not $jdk) { throw 'A JDK 17 nem talalhato a telepites utan (C:\Program Files\Eclipse Adoptium).' }
    Set-UserEnv 'JAVA_HOME' $jdk
    Add-UserPath (Join-Path $jdk 'bin')
    Info "JAVA_HOME = $jdk"

    # ------------------------------------------------------------------
    Step '4/8 Flutter SDK'
    if (-not (Test-Path $Flutter)) {
        Exec 'git' @('clone', 'https://github.com/flutter/flutter.git', '-b', 'stable', '--depth', '1', $FlutterDir)
    } else { Info 'Mar telepitve van.' }
    Add-UserPath (Join-Path $FlutterDir 'bin')
    & git config --global --add safe.directory ($FlutterDir -replace '\\', '/') | Out-Null
    Exec $Flutter @('config', '--no-analytics')
    Exec $Flutter @('--version')

    # ------------------------------------------------------------------
    Step '5/8 Android SDK (parancssori eszkozok)'
    $sdkmanager = Join-Path $AndroidSdk 'cmdline-tools\latest\bin\sdkmanager.bat'
    if (-not (Test-Path $sdkmanager)) {
        $zip = Join-Path $env:TEMP 'cmdline-tools.zip'
        $tmp = Join-Path $env:TEMP 'cmdline-tools-extract'
        Info 'Letoltes...'
        Invoke-WebRequest -Uri $CmdlineUrl -OutFile $zip -UseBasicParsing
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $dest = Join-Path $AndroidSdk 'cmdline-tools\latest'
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
        Move-Item -Path (Join-Path $tmp 'cmdline-tools') -Destination $dest
        Remove-Item $zip -Force -ErrorAction SilentlyContinue
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    } else { Info 'Mar telepitve van.' }
    Set-UserEnv 'ANDROID_HOME' $AndroidSdk
    Set-UserEnv 'ANDROID_SDK_ROOT' $AndroidSdk

    Info 'Licencek elfogadasa...'
    (1..80 | ForEach-Object { 'y' }) | & $sdkmanager "--sdk_root=$AndroidSdk" --licenses | Out-Null
    Info 'SDK csomagok telepitese...'
    Exec $sdkmanager @("--sdk_root=$AndroidSdk", 'platform-tools', 'platforms;android-35', 'build-tools;35.0.0')
    Add-UserPath (Join-Path $AndroidSdk 'platform-tools')

    Exec $Flutter @('config', '--android-sdk', $AndroidSdk)
    Exec $Flutter @('config', '--jdk-dir', $jdk)

    # ------------------------------------------------------------------
    Step '6/8 Android projektmappa letrehozasa (ha meg nincs)'
    Set-Location $ProjectDir
    if (-not (Test-Path (Join-Path $ProjectDir 'pubspec.yaml'))) {
        throw "Nincs pubspec.yaml itt: $ProjectDir. A scriptet a kicsomagolt oraleolvaso mappabol futtasd."
    }
    if (-not (Test-Path (Join-Path $ProjectDir 'android'))) {
        # Ideiglenes mappaba generaljuk, hogy a lib/ es a pubspec.yaml ne irodjon felul.
        $gen = Join-Path $env:TEMP 'meter_reader_create'
        if (Test-Path $gen) { Remove-Item $gen -Recurse -Force }
        Exec $Flutter @('create', '--org', 'hu.example', '--project-name', 'meter_reader', '--platforms', 'android', $gen)
        Copy-Item (Join-Path $gen 'android') (Join-Path $ProjectDir 'android') -Recurse
        foreach ($f in @('.gitignore', '.metadata', 'analysis_options.yaml')) {
            $src = Join-Path $gen $f
            $dst = Join-Path $ProjectDir $f
            if ((Test-Path $src) -and -not (Test-Path $dst)) { Copy-Item $src $dst }
        }
        Remove-Item $gen -Recurse -Force -ErrorAction SilentlyContinue
    } else { Info 'Az android mappa mar letezik.' }

    # ------------------------------------------------------------------
    Step '7/8 Android beallitasok (internet engedely, http, minSdk 24)'
    $utf8 = New-Object System.Text.UTF8Encoding $false

    $manifest = Join-Path $ProjectDir 'android\app\src\main\AndroidManifest.xml'
    $txt = [IO.File]::ReadAllText($manifest)
    if ($txt -notmatch 'android.permission.INTERNET') {
        $txt = $txt -replace '<application', ('<uses-permission android:name="android.permission.INTERNET"/>' + "`r`n    " + '<application')
    }
    if ($txt -notmatch 'android.permission.REQUEST_INSTALL_PACKAGES') {
        $txt = $txt -replace '<application', ('<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>' + "`r`n    " + '<application')
    }
    if ($txt -notmatch 'android.permission.CAMERA') {
        $txt = $txt -replace '<application', ('<uses-permission android:name="android.permission.CAMERA"/>' + "`r`n    " + '<application')
    }
    # a telefonon latszo nev: Oraleolvaso (XML entitasokkal, hogy a script ASCII maradjon)
    $txt = $txt -replace 'android:label="[^"]*"', 'android:label="&#211;raleolvas&#243;"'
    if ($txt -notmatch 'usesCleartextTraffic') {
        $txt = $txt -replace '<application', '<application android:usesCleartextTraffic="true"'
    }
    [IO.File]::WriteAllText($manifest, $txt, $utf8)
    # ikon es inditokepernyo (splash) a branding mappabol
    $brand = Join-Path $ProjectDir 'branding\android_res'
    if (Test-Path $brand) {
        Copy-Item (Join-Path $brand '*') (Join-Path $ProjectDir 'android\app\src\main\res') -Recurse -Force
        # regi, ketszer definialt ic_launcher_background szin eltavolitasa (Duplicate resources hiba)
        $resDir = Join-Path $ProjectDir 'android\app\src\main\res'
        $oldColors = Join-Path $resDir 'values\colors.xml'
        if ((Test-Path $oldColors) -and (Test-Path (Join-Path $resDir 'values\ic_launcher_background.xml'))) {
            $cx = [IO.File]::ReadAllText($oldColors)
            if ($cx -match 'ic_launcher_background') {
                $cx = [regex]::Replace($cx, '[ \t]*<color\s+name="ic_launcher_background"[^>]*>[^<]*</color>\s*', '')
                if ($cx -notmatch '<color\s') { Remove-Item $oldColors -Force }
                else { [IO.File]::WriteAllText($oldColors, $cx, (New-Object System.Text.UTF8Encoding($false))) }
                Info 'Regi colors.xml ic_launcher_background bejegyzese eltavolitva.'
            }
        }
        # a flutter create altal generalt, mar nem ervenyes alap teszt torlese
        $defTest = Join-Path $ProjectDir 'test\widget_test.dart'
        if ((Test-Path $defTest) -and ([IO.File]::ReadAllText($defTest) -match 'MyApp')) { Remove-Item $defTest -Force }
        Write-Host 'Ikon es inditokepernyo beallitva.'
    }

    $gradleKts = Join-Path $ProjectDir 'android\app\build.gradle.kts'
    $gradleGroovy = Join-Path $ProjectDir 'android\app\build.gradle'
    if (Test-Path $gradleKts) {
        $g = [IO.File]::ReadAllText($gradleKts)
        $g = $g -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24'
        [IO.File]::WriteAllText($gradleKts, $g, $utf8)
    } elseif (Test-Path $gradleGroovy) {
        $g = [IO.File]::ReadAllText($gradleGroovy)
        $g = $g -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24'
        $g = $g -replace 'minSdk\s*=?\s*flutter\.minSdkVersion', 'minSdk = 24'
        [IO.File]::WriteAllText($gradleGroovy, $g, $utf8)
    } else {
        Warn 'Nem talaltam android\app\build.gradle(.kts) fajlt, a minSdk-t allitsd kezzel 24-re.'
    }

    # R8 / ML Kit: a nem hasznalt nyelvi modulok hianyzo osztalyainak figyelmen kivul hagyasa
    $proguard = Join-Path $ProjectDir 'android\app\proguard-rules.pro'
    $rules = @'
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
'@
    [IO.File]::WriteAllText($proguard, $rules, $utf8)

    $patched = $false
    if (Test-Path $gradleKts) {
        $g = [IO.File]::ReadAllText($gradleKts)
        if ($g -match 'proguard-rules\.pro') { $patched = $true }
        else {
            $new = $g -replace '(signingConfig\s*=\s*signingConfigs\.getByName\("debug"\))', ('$1' + "`r`n            isMinifyEnabled = true`r`n            isShrinkResources = true`r`n" + '            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")')
            if ($new -ne $g) { [IO.File]::WriteAllText($gradleKts, $new, $utf8); $patched = $true }
        }
    } elseif (Test-Path $gradleGroovy) {
        $g = [IO.File]::ReadAllText($gradleGroovy)
        if ($g -match 'proguard-rules\.pro') { $patched = $true }
        else {
            $new = $g -replace '(signingConfig\s+signingConfigs\.debug)', ('$1' + "`r`n            minifyEnabled true`r`n            shrinkResources true`r`n" + "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'")
            if ($new -ne $g) { [IO.File]::WriteAllText($gradleGroovy, $new, $utf8); $patched = $true }
        }
    }
    if (-not $patched) { Warn 'A release buildType automatikus modositasa nem sikerult; a naplot kuldd el.' }

    # sajat alkalmazas-azonosito es release alairas (android_patch.ps1)
    $patchScript = Join-Path $ProjectDir 'android_patch.ps1'
    if ((Test-Path $patchScript) -and (Test-Path (Join-Path $ProjectDir 'android'))) { & $patchScript -ProjectDir $ProjectDir }

    # ------------------------------------------------------------------
    Step '8/8 Csomagok, elemzes, forditas'
    Exec $Flutter @('pub', 'get')
    Info 'flutter analyze (a hibaja nem allitja meg a forditast):'
    & $Flutter analyze
    $stamp = (Get-Date).ToString('yyyy.MM.dd_HH:mm')
    Exec $Flutter @('build', 'apk', '--release', "--dart-define=BUILD_TIME=$stamp")

    $apk = Join-Path $ProjectDir 'build\app\outputs\flutter-apk\app-release.apk'
    if (Test-Path $apk) {
        Copy-Item $apk (Join-Path $ProjectDir 'oraleolvaso.apk') -Force
        Write-Host ""
        Write-Host "KESZ! APK: $ProjectDir\oraleolvaso.apk" -ForegroundColor Green
        Write-Host "Telepites a telefonra: masold at, vagy USB-n: adb install -r oraleolvaso.apk" -ForegroundColor Green
        Start-Process explorer.exe -ArgumentList "/select,`"$ProjectDir\oraleolvaso.apk`""
    } else {
        throw 'A forditas lefutott, de az APK nem talalhato.'
    }
}
catch {
    Write-Host ""
    Write-Host "HIBA: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "A teljes naplo: $ProjectDir\setup_build.log - ezt kuldd el, es javitom." -ForegroundColor Red
}
finally {
    Stop-Transcript | Out-Null
}
