# Builds Risico into build\Risico.exe.
#
# Runs the rules tests first and stops if any fail, so a broken build never
# reaches the desktop. Everything is headless - the Godot editor never opens.
#
#   powershell -ExecutionPolicy Bypass -File build.ps1
#   powershell -ExecutionPolicy Bypass -File build.ps1 -SkipTests

param(
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$godot = Join-Path $root "tools\godot\Godot_v4.2.2-stable_win64_console.exe"
$project = Join-Path $root "game"
$outDir = Join-Path $root "build"
$exe = Join-Path $outDir "Risico.exe"
$icon = Join-Path $outDir "risico.ico"
$rcedit = Join-Path $root "tools\rcedit.exe"

if (-not (Test-Path $godot)) { throw "Godot not found at $godot" }
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

Write-Host "==> importing assets"
& $godot --headless --path $project --import | Out-Null

if (-not $SkipTests) {
    Write-Host "==> rules and map checks"
    & $godot --headless --path $project --script res://dev/tests.gd
    if ($LASTEXITCODE -ne 0) { throw "tests failed - build stopped" }
}

Write-Host "==> exporting"
& $godot --headless --path $project --export-release "Windows Desktop" $exe
if (-not (Test-Path $exe)) { throw "export produced no executable" }

# The executable icon is stamped by Godot itself during the export above, via
# the rcedit path in its editor settings. Doing it here instead would corrupt
# the build: Godot appends the pck to the end of the exe, and rewriting PE
# resources afterwards invalidates it, so the game boots to "pck file missing".

Write-Host "==> android project"
# Godot's Gradle template goes in game\android\build; Risico's own Android files
# (the turn notifications) are in android\ and are laid over it every build.
$template = Join-Path $root "tools\godot\editor_data\export_templates\4.2.2.stable"
$gradleDir = Join-Path $project "android\build"
if (-not (Test-Path (Join-Path $gradleDir "build.gradle"))) {
    New-Item -ItemType Directory -Force -Path $gradleDir | Out-Null
    Expand-Archive -Path (Join-Path $template "android_source.zip") -DestinationPath $gradleDir -Force
    New-Item -ItemType File -Force -Path (Join-Path $gradleDir ".gdignore") | Out-Null
    Copy-Item (Join-Path $template "version.txt") (Join-Path $project "android\.build_version")
}
Copy-Item -Path (Join-Path $root "android\*") -Destination $gradleDir -Recurse -Force
# Without a Gradle daemon the export ends when the build does; a daemon keeps
# Godot (and so this script) waiting forever.
$props = Join-Path $gradleDir "gradle.properties"
if (-not (Select-String -Path $props -Pattern "org.gradle.daemon" -Quiet)) {
    Add-Content -Path $props -Value "`norg.gradle.daemon=false"
}

Write-Host "==> exporting android"
# apksigner finds Java through JAVA_HOME, not Godot's editor setting; without it
# the export still writes an apk, but an unsigned one that won't install.
$env:JAVA_HOME = "D:\dev\jdk17"
# The Android project is a Gradle build (it carries the turn notifications);
# Gradle keeps its cache on D: like the other tools.
$env:ANDROID_HOME = "D:\dev\android-sdk"
$env:GRADLE_USER_HOME = "D:\dev\gradle-home"
$apk = Join-Path $outDir "Risico.apk"
if (Test-Path $apk) { Remove-Item $apk }
$gradleApk = Join-Path $gradleDir "build\outputs\apk\debug\android_debug.apk"
if (Test-Path $gradleApk) { Remove-Item $gradleApk }
& $godot --headless --path $project --export-debug "Android" $apk
# Gradle's own copy step can skip itself as "up to date"; take the apk from
# Gradle's output when that happens.
if (-not (Test-Path $apk) -and (Test-Path $gradleApk)) { Copy-Item $gradleApk $apk }
if (-not (Test-Path $apk)) { throw "export produced no apk" }

$size = [math]::Round((Get-Item $exe).Length / 1MB, 1)
$apkSize = [math]::Round((Get-Item $apk).Length / 1MB, 1)
Write-Host ""
Write-Host "built $exe ($size MB)" -ForegroundColor Green
Write-Host "built $apk ($apkSize MB)" -ForegroundColor Green
