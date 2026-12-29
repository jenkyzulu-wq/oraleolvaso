# Meter reader - gyors fordito script (a fejlesztokornyezetet a setup_and_build.bat mar telepitette)
#
# Hasznalat (PowerShell vagy a build.bat-on keresztul):
#   build.bat                 -> release APK
#   build.bat debug           -> debug APK (gyorsabb, nagyobb)
#   build.bat release clean   -> elotte flutter clean
#   build.bat release install -> fordit, majd telepit a USB-n csatlakozott telefonra
#   build.bat analyze         -> csak flutter pub get + flutter analyze

param(
    [string]$Mode = 'release',
    [string]$Opt1 = '',
    [string]$Opt2 = ''
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$ProjectDir = $PSScriptRoot
$ToolsDir   = 'C:\Claude\tools'
$FlutterDir = Join-Path $ToolsDir 'flutter'
$AndroidSdk = Join-Path $ToolsDir 'android-sdk'
$Flutter    = Join-Path $FlutterDir 'bin\flutter.bat'

$opts = @($Opt1, $Opt2) | ForEach-Object { $_.ToLower() }
$doClean   = $opts -contains 'clean'
$doInstall = $opts -contains 'install'
$Mode = $Mode.ToLower()
if ($Mode -eq 'clean')   { $Mode = 'release'; $doClean = $true }
if ($Mode -eq 'install') { $Mode = 'release'; $doInstall = $true }

Start-Transcript -Path (Join-Path $ProjectDir 'build.log') -Force | Out-Null

function Step([string]$m) { Write-Host ""; Write-Host "=== $m ===" -ForegroundColor Cyan }
function Info([string]$m) { Write-Host $m -ForegroundColor Gray }

function Exec {
    param([string]$File, [string[]]$Arguments)
    Write-Host "> $File $($Arguments -join ' ')" -ForegroundColor DarkGray
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) { throw "A(z) '$File' parancs hibaval tert vissza (kod: $LASTEXITCODE)." }
}

try {
    Step 'Kornyezet ellenorzese'
    if (-not (Test-Path $Flutter)) {
        throw "A Flutter nem talalhato itt: $Flutter. Futtasd elobb a setup_and_build.bat fajlt."
    }
    if (-not (Test-Path (Join-Path $ProjectDir 'android'))) {
        throw 'Hianyzik az android mappa. Futtasd elobb a setup_and_build.bat fajlt.'
    }

    # JAVA_HOME / ANDROID_HOME, ha az aktualis munkamenetben hianyoznak
    if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
        $jdk = Get-ChildItem 'C:\Program Files\Eclipse Adoptium' -Directory -Filter 'jdk-17*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($jdk) { $env:JAVA_HOME = $jdk.FullName }
    }
    if ($env:JAVA_HOME) { $env:Path = "$(Join-Path $env:JAVA_HOME 'bin');$env:Path" }
    if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = $AndroidSdk }
    if (-not $env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME }
    $env:Path = "$(Join-Path $FlutterDir 'bin');$(Join-Path $env:ANDROID_HOME 'platform-tools');$env:Path"

    Info "Flutter:      $Flutter"
    Info "JAVA_HOME:    $env:JAVA_HOME"
    Info "ANDROID_HOME: $env:ANDROID_HOME"

    Set-Location $ProjectDir

    # CAMERA engedely a manifestben (a sajat kameranezethez kell)
    $manifest = Join-Path $ProjectDir 'android\app\src\main\AndroidManifest.xml'
    if (Test-Path $manifest) {
        $txt = [IO.File]::ReadAllText($manifest)
        # a telefonon latszo nev: Oraleolvaso (XML entitasokkal, hogy a script ASCII maradjon)
        $newTxt = $txt -replace 'android:label="meter_reader"', 'android:label="&#211;raleolvas&#243;"'
        if ($newTxt -ne $txt) {
            $txt = $newTxt
            [IO.File]::WriteAllText($manifest, $txt, (New-Object System.Text.UTF8Encoding $false))
            Info 'Az alkalmazas neve: Oraleolvaso.'
        }
        if ($txt -notmatch 'android.permission.REQUEST_INSTALL_PACKAGES') {
            $txt = $txt -replace '<application', ('<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>' + "`r`n    " + '<application')
            [IO.File]::WriteAllText($manifest, $txt, (New-Object System.Text.UTF8Encoding $false))
            Info 'REQUEST_INSTALL_PACKAGES engedely hozzaadva a manifesthez (frissites telepitese az appbol).'
        }
        if ($txt -notmatch 'android.permission.CAMERA') {
            $txt = $txt -replace '<application', ('<uses-permission android:name="android.permission.CAMERA"/>' + "`r`n    " + '<application')
            [IO.File]::WriteAllText($manifest, $txt, (New-Object System.Text.UTF8Encoding $false))
            Info 'CAMERA engedely hozzaadva a manifesthez.'
        }
    }

    if (Test-Path (Join-Path $ProjectDir 'android')) {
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
        Info 'Ikon es inditokepernyo beallitva.'
    }
    }

    # sajat alkalmazas-azonosito es release alairas (android_patch.ps1)
    $patchScript = Join-Path $ProjectDir 'android_patch.ps1'
    if ((Test-Path $patchScript) -and (Test-Path (Join-Path $ProjectDir 'android'))) { & $patchScript -ProjectDir $ProjectDir }

    if ($doClean) {
        Step 'flutter clean'
        Exec $Flutter @('clean')
    }

    # regi, mar nem hasznalt forrasfajlok (a zip kicsomagolasa nem torli oket)
    foreach ($old in @('lib\services\tesseract_service.dart')) {
        $oldPath = Join-Path $ProjectDir $old
        if (Test-Path $oldPath) { Remove-Item $oldPath -Force; Info "Regi fajl torolve: $old" }
    }

    Step 'flutter pub get'
    Exec $Flutter @('pub', 'get')

    Step 'flutter analyze (a hibaja nem allitja meg a forditast)'
    & $Flutter analyze

    if ($Mode -eq 'analyze') {
        Write-Host ""
        Write-Host 'Az elemzes kesz (nincs forditas).' -ForegroundColor Green
        return
    }

    if ($Mode -ne 'release' -and $Mode -ne 'debug') {
        throw "Ismeretlen mod: '$Mode'. Hasznalhato: release, debug, analyze."
    }

    Step "APK forditasa ($Mode)"
    $stamp = (Get-Date).ToString('yyyy.MM.dd_HH:mm')
    Exec $Flutter @('build', 'apk', "--$Mode", "--dart-define=BUILD_TIME=$stamp")

    $apk = Join-Path $ProjectDir "build\app\outputs\flutter-apk\app-$Mode.apk"
    if (-not (Test-Path $apk)) { throw "A forditas lefutott, de az APK nem talalhato: $apk" }

    $out = Join-Path $ProjectDir "oraleolvaso-$Mode.apk"
    Copy-Item $apk $out -Force
    $mb = [math]::Round((Get-Item $out).Length / 1MB, 1)
    Write-Host ""
    Write-Host "KESZ! $out ($mb MB)" -ForegroundColor Green

    if ($doInstall) {
        Step 'Telepites a csatlakoztatott telefonra'
        $adb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
        if (-not (Test-Path $adb)) { throw "Az adb nem talalhato: $adb" }
        $devices = & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' }
        if (-not $devices) {
            Write-Host 'Nincs engedelyezett USB-s eszkoz. Kapcsold be a telefonon az USB-hibakeresest, es fogadd el a kerest.' -ForegroundColor Yellow
        } else {
            Exec $adb @('install', '-r', $out)
            Write-Host 'Telepitve.' -ForegroundColor Green
        }
    } elseif (-not $env:METER_NOPAUSE) {
        Start-Process explorer.exe -ArgumentList "/select,`"$out`""
    }
}
catch {
    $global:BuildFailed = $true
    Write-Host ""
    Write-Host "HIBA: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "A teljes naplo: $ProjectDir\build.log - ezt kuldd el, es javitom." -ForegroundColor Red
}
finally {
    Stop-Transcript | Out-Null
}
if ($global:BuildFailed) { exit 1 }
