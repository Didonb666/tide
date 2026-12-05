# 本地编译 mihomo core.aar（只需跑一次，之后 APK 构建直接复用）
#
# 前置：Go 1.2x、Android NDK（C:\Android\Sdk\ndk\<ver>）、JDK 21
# 产物：android\app\libs\core.aar

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# ---------- 环境 ----------
$jdk = Get-ChildItem "C:\jdk21" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if ($jdk) { $env:JAVA_HOME = $jdk.FullName }

$ndk = Get-ChildItem "C:\Android\Sdk\ndk" -Directory | Sort-Object Name -Descending | Select-Object -First 1
if (-not $ndk) { throw "找不到 NDK，请先装 C:\Android\Sdk\ndk" }
$env:ANDROID_HOME = "C:\Android\Sdk"
$env:ANDROID_SDK_ROOT = "C:\Android\Sdk"
$env:ANDROID_NDK_HOME = $ndk.FullName
$env:ANDROID_NDK_ROOT = $ndk.FullName
$env:GOFLAGS = "-mod=mod"

Write-Host "[env] NDK = $($ndk.FullName)" -ForegroundColor DarkGray
Write-Host "[env] JAVA_HOME = $($env:JAVA_HOME)" -ForegroundColor DarkGray

# ---------- 1. 克隆 mihomo ----------
$mihomoDir = Join-Path $root "native\mihomo"
if (-not (Test-Path $mihomoDir)) {
  Write-Host "[1/5] 克隆 mihomo v1.19.33 ..." -ForegroundColor Cyan
  New-Item -ItemType Directory -Force (Join-Path $root "native") | Out-Null
  git clone --depth 1 --branch v1.19.33 https://github.com/MetaCubeX/mihomo.git $mihomoDir
} else {
  Write-Host "[1/5] mihomo 源码已存在，跳过克隆" -ForegroundColor DarkGray
}

# ---------- 2. 打补丁（跳过 packages.xml） ----------
Write-Host "[2/5] 应用 buildAndroidRules 补丁 ..." -ForegroundColor Cyan
$py = @"
import re
from pathlib import Path
p = Path(r'$mihomoDir\listener\sing_tun\server_android.go')
src = p.read_text(encoding='utf-8')
pattern = r'func \(l \*Listener\) buildAndroidRules\(tunOptions \*tun\.Options\) error \{.*?\n\}'
replacement = (
    'func (l *Listener) buildAndroidRules(tunOptions *tun.Options) error {\n'
    '\t// PATCHED: 普通 App 无权读取 /data/system/packages.xml。\n'
    '\t_ = tunOptions\n'
    '\treturn nil\n'
    '}'
)
patched, count = re.subn(pattern, replacement, src, count=1, flags=re.S)
if count != 1:
    raise SystemExit('patch failed: anchor not found')
p.write_text(patched, encoding='utf-8')
print('patched buildAndroidRules -> no-op')
"@
$pythonExe = "C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
if (-not (Test-Path $pythonExe)) { $pythonExe = "python" }
$tmp = Join-Path $env:TEMP "patch_mihomo.py"
Set-Content -Path $tmp -Value $py -Encoding UTF8
& $pythonExe $tmp

# ---------- 3. 安装 gomobile ----------
Write-Host "[3/5] 安装 gomobile ..." -ForegroundColor Cyan
go install golang.org/x/mobile/cmd/gomobile@latest
go install golang.org/x/mobile/cmd/gobind@latest
$env:Path = "$(go env GOPATH)\bin;" + $env:Path
gomobile init

# ---------- 4. 拉依赖 ----------
Write-Host "[4/5] 拉取依赖 ..." -ForegroundColor Cyan
Push-Location (Join-Path $root "native\corebridge")
go mod download
go mod tidy -e

# ---------- 5. 编译 ----------
Write-Host "[5/5] 编译 core.aar（约 10~20 分钟）..." -ForegroundColor Cyan
gomobile bind `
  -target=android/arm64 `
  -androidapi 26 `
  -javapkg com.tide `
  -tags with_gvisor `
  -ldflags "-s -w -extldflags=-Wl,-z,max-page-size=16384" `
  -o core.aar .
Pop-Location

# ---------- 拷贝到 App ----------
$aar = Join-Path $root "native\corebridge\core.aar"
if (-not (Test-Path $aar)) { throw "编译失败：没有生成 core.aar" }
New-Item -ItemType Directory -Force (Join-Path $root "android\app\libs") | Out-Null
Copy-Item $aar (Join-Path $root "android\app\libs\core.aar") -Force

$size = [math]::Round((Get-Item $aar).Length / 1MB, 1)
Write-Host ""
Write-Host "✅ core.aar 就位（$size MB）→ android\app\libs\core.aar" -ForegroundColor Green
