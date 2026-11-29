# ============================================================
# 部署后自动验证（Windows PowerShell）
# 用法：把 $BASE_URL 改成你的服务器地址，然后： .\deploy-verify.ps1
# ============================================================
param(
    [string]$BaseUrl = "http://localhost:8080/library",
    [int]$TimeoutSec = 120
)

$ErrorActionPreference = "Continue"

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Library Web —— 部署验证" -ForegroundColor Cyan
Write-Host " Base URL: $BaseUrl" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 工具函数
function Test-Endpoint {
    param([string]$Url, [int]$ExpectStatus = 200, [string]$Keyword = "")
    try {
        $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 5
        $body = $resp.Content
        $hit = [string]::IsNullOrEmpty($Keyword) -or $body -match [regex]::Escape($Keyword)
        $statusOk = $resp.StatusCode -eq $ExpectStatus
        if ($statusOk -and $hit) {
            Write-Host "  ✅ $Url  [$($resp.StatusCode)]" -ForegroundColor Green
            return $true
        } else {
            Write-Host "  ❌ $Url  status=$($resp.StatusCode) expect=$ExpectStatus hit=$hit" -ForegroundColor Red
            return $false
        }
    } catch {
        Write-Host "  ❌ $Url  异常：$($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Wait-Ready {
    param([string]$Url, [int]$Timeout)
    Write-Host "⏳ 等待应用就绪（超时 ${Timeout}s）..." -ForegroundColor Yellow
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Timeout * 1000) {
        try {
            $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 5
            if ($resp.StatusCode -eq 200) {
                Write-Host "  ✅ $Url  已就绪（耗时 $([math]::Round($sw.Elapsed.TotalSeconds,1))s）" -ForegroundColor Green
                return $true
            }
        } catch {}
        Start-Sleep -Seconds 3
    }
    Write-Host "  ❌ 超时" -ForegroundColor Red
    return $false
}

# 1. 等应用起来
if (-not (Wait-Ready "$BaseUrl/health" $TimeoutSec)) {
    Write-Host "`n应用没起来，后续验证跳过。先检查 Tomcat 日志。" -ForegroundColor Red
    exit 1
}

# 2. 健康检查细节
Write-Host "`n🔍 健康检查" -ForegroundColor Cyan
Test-Endpoint "$BaseUrl/health" 200 "status=UP"

# 3. 欢迎页
Write-Host "`n🔍 欢迎页" -ForegroundColor Cyan
Test-Endpoint "$BaseUrl/" 200 "图书管理系统"

# 4. 未登录访问业务页 → 应跳 /login
Write-Host "`n🔍 未登录拦截" -ForegroundColor Cyan
try {
    $resp = Invoke-WebRequest -Uri "$BaseUrl/book" -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 0
    Write-Host "  ❌ 预期 302 跳登录，却 200" -ForegroundColor Red
} catch {
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode -eq 302) {
        Write-Host "  ✅ /book → 302 跳 /login" -ForegroundColor Green
    } else {
        Write-Host "  ❌ 异常：$($_.Exception.Message)" -ForegroundColor Red
    }
}

# 5. 登录页
Write-Host "`n🔍 登录页" -ForegroundColor Cyan
Test-Endpoint "$BaseUrl/login" 200 "管理员登录"

# 6. 尝试登录（如果能拿到 session，再测业务页）
Write-Host "`n🔍 登录流程 (admin / 123456)" -ForegroundColor Cyan
try {
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $resp = Invoke-WebRequest -Uri "$BaseUrl/login" -UseBasicParsing -TimeoutSec 10 -WebSession $session
    # 提取 CSRF（本项目没 CSRF，直接 POST）
    $body = @{ username = "admin"; password = "123456" }
    $postResp = Invoke-WebRequest -Uri "$BaseUrl/login" -UseBasicParsing -TimeoutSec 10 `
                  -Method Post -Body $body -ContentType "application/x-www-form-urlencoded; charset=UTF-8" `
                  -WebSession $session -MaximumRedirection 5
    if ($postResp.Content -match "系统管理员" -or $postResp.Content -match "你好") {
        Write-Host "  ✅ 登录成功" -ForegroundColor Green

        # 登录后访问业务页
        Write-Host "`n🔍 登录后业务页" -ForegroundColor Cyan
        Test-Endpoint "$BaseUrl/book" 200 "图书管理"
        Test-Endpoint "$BaseUrl/reader" 200 "读者管理"
        Test-Endpoint "$BaseUrl/borrow" 200 "借阅"
    } else {
        Write-Host "  ❌ 登录失败：$($postResp.StatusCode)" -ForegroundColor Red
        Write-Host "     页面片段：$($postResp.Content.Substring(0, [Math]::Min(300, $postResp.Content.Length)))" -ForegroundColor Yellow
    }
} catch {
    Write-Host "  ❌ 登录异常：$($_.Exception.Message)" -ForegroundColor Red
}

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host " 完成。" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
