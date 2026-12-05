# 本地一键打 Android Release APK
#
# 用法：
#   .\scripts\build_apk_local.ps1                     # 用默认授权地址
#   .\scripts\build_apk_local.ps1 -Api https://xxx    # 指定授权地址
#   .\scripts\build_apk_local.ps1 -Debug              # 出 debug 包（更快，用于自测）
#   .\scripts\build_apk_local.ps1 -Install            # 出包后直接 adb install -r
#
# 前置条件（一次配好即可）：
#   1. Flutter 在 C:\flutter-sdk
#   2. Android SDK 在 C:\Android\Sdk（含 platform-tools / build-tools / platforms）
#   3. JDK 21 在 C:\jdk21\jdk-*
#   4. android\app\libs\core.aar 存在（从 GitHub Actions 的 mihomo-core-aar 产物解压一次）

param(
  [string]$Api = "https://merge-vintage-bras-called.trycloudflare.com",
  [switch]$Debug,
  [switch]$Install
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# ---------- 1. 环境 ----------
$flutterBin = "C:\flutter-sdk\flutter\bin"
$androidSdk = "C:\Android\Sdk"

$jdk = Get-ChildItem "C:\jdk21" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if ($jdk) {
  $env:JAVA_HOME = $jdk.FullName
  Write-Host "[env] JAVA_HOME = $($jdk.FullName)" -ForegroundColor DarkGray
} else {
  Write-Warning "没找到 C:\jdk21 下的 JDK，Gradle 可能会失败"
}

$env:ANDROID_HOME = $androidSdk
$env:ANDROID_SDK_ROOT = $androidSdk
$env:Path = "$flutterBin;$androidSdk\platform-tools;$($env:JAVA_HOME)\bin;" + $env:Path
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"

# ---------- 2. 前置检查 ----------
if (-not (Test-Path "android\app\libs\core.aar")) {
  Write-Host ""
  Write-Host "缺少 android\app\libs\core.aar" -ForegroundColor Red
  Write-Host "  1) 打开 https://github.com/Didonb666/tide/actions" -ForegroundColor Yellow
  Write-Host "  2) 随便一次运行 → 页面底部 Artifacts → 下载 mihomo-core-aar" -ForegroundColor Yellow
  Write-Host "  3) 解压后把 core.aar 放到 android\app\libs\" -ForegroundColor Yellow
  Write-Host "  （只需下载一次，之后不用再管）" -ForegroundColor Yellow
  exit 1
}

# ---------- 2.5 生成启动图标（每次都跑，避免 flutter create 覆盖成默认图标） ----------
Write-Host "[icon] 生成启动图标..." -ForegroundColor Cyan
dart run flutter_launcher_icons *> $null

# ---------- 3. 构建 ----------
$start = Get-Date
if ($Debug) {
  Write-Host "[build] debug APK（快，用于自测）" -ForegroundColor Cyan
  flutter build apk --debug --target-platform android-arm64 `
    --dart-define=LICENSE_API=$Api --dart-define=LICENSE_ENFORCE=true
  $apk = "build\app\outputs\flutter-apk\app-debug.apk"
} else {
  Write-Host "[build] release APK（arm64）" -ForegroundColor Cyan
  flutter build apk --release --target-platform android-arm64 `
    --dart-define=LICENSE_API=$Api --dart-define=LICENSE_ENFORCE=true
  $apk = "build\app\outputs\flutter-apk\app-release.apk"
}

if (-not (Test-Path $apk)) {
  Write-Host "构建失败：没找到 $apk" -ForegroundColor Red
  exit 1
}

$size = [math]::Round((Get-Item $apk).Length / 1MB, 1)
$cost = [math]::Round(((Get-Date) - $start).TotalSeconds, 0)
Write-Host ""
Write-Host "✅ $apk  ($size MB, 用时 ${cost}s)" -ForegroundColor Green

# ---------- 4. 可选安装 ----------
if ($Install) {
  Write-Host "[adb] 安装到已连接设备..." -ForegroundColor Cyan
  adb install -r $apk
}