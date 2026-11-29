# ============================================================
# 一键启动（Windows PowerShell）—— 本地 Tomcat
# 步骤：打包 WAR → 找 Tomcat → 停旧进程 → 复制 WAR → 启动 → 浏览器打开
# ============================================================
param(
    [string]$TomcatHome = "",
    [string]$Port = "8080"
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path | Split-Path -Parent

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Library Web —— 一键启动 (Windows)" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 1. Maven 打包
Write-Host "`n📦 Maven 打包..." -ForegroundColor Yellow
Push-Location $ProjectRoot
try {
    mvn.cmd clean package -DskipTests -q
    if ($LASTEXITCODE -ne 0) { throw "Maven 打包失败" }
    Write-Host "  ✅ 打包成功：target\library.war" -ForegroundColor Green
} finally { Pop-Location }

$war = Join-Path $ProjectRoot "target\library.war"
if (-not (Test-Path $war)) { throw "没找到 WAR：$war" }

# 2. 找 Tomcat
if (-not $TomcatHome) {
    $candidates = @($env:CATALINA_HOME, $env:TOMCAT_HOME) | Where-Object { $_ -and (Test-Path "$_/bin/catalina.bat") }
    if ($candidates.Count -eq 0) {
        Write-Host "❌ 找不到 Tomcat" -ForegroundColor Red
        Write-Host "  请设置 `$env:CATALINA_HOME 或 `$env:TOMCAT_HOME，或者 -TomcatHome 参数" -ForegroundColor Yellow
        exit 1
    }
    $TomcatHome = $candidates[0]
}
$TomcatHome = (Resolve-Path $TomcatHome).Path
Write-Host "`n🐱 Tomcat: $TomcatHome" -ForegroundColor Yellow

# 3. 停 Tomcat（如果在跑）
$stopBat = Join-Path $TomcatHome "bin\shutdown.bat"
if (Test-Path $stopBat) {
    Write-Host "⏹  停 Tomcat..." -ForegroundColor Yellow
    & cmd /c "$stopBat" 2>$null; Start-Sleep -Seconds 3
}

# 4. 清理旧解压目录
$warName = [System.IO.Path]::GetFileNameWithoutExtension($war)   # library
$webapps = Join-Path $TomcatHome "webapps"
$oldWar = Join-Path $webapps "$warName.war"
$oldDir = Join-Path $webapps "$warName"
if (Test-Path $oldDir) { Remove-Item -Recurse -Force $oldDir; Write-Host "  🗑  删旧 $warName/" -ForegroundColor Gray }
if (Test-Path $oldWar) { Remove-Item -Force $oldWar; Write-Host "  🗑  删旧 $warName.war" -ForegroundColor Gray }

# 5. 复制 WAR
Copy-Item $war $webapps -Force
Write-Host "  ✅ 复制 $warName.war → webapps/" -ForegroundColor Green

# 6. 启动
$startBat = Join-Path $TomcatHome "bin\startup.bat"
Write-Host "`n🚀 启动 Tomcat..." -ForegroundColor Yellow
& cmd /c "$startBat" 2>$null

Write-Host "`n⏳ 等待应用就绪（最多 90 秒）..." -ForegroundColor Yellow
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 3
    try {
        $resp = Invoke-WebRequest -Uri "http://localhost:$Port/library/health" -UseBasicParsing -TimeoutSec 3
        if ($resp.StatusCode -eq 200) {
            Write-Host "  ✅ 应用已就绪（$($i*3)s）" -ForegroundColor Green
            break
        }
    } catch {}
    if ($i -eq 29) { Write-Host "  ⚠️  超时，可能还要再等几秒" -ForegroundColor Yellow }
}

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host " 浏览器打开: http://localhost:$Port/library/" -ForegroundColor Cyan
Write-Host " 管理员账号: admin  密码: 123456" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Start-Process "http://localhost:$Port/library/"
