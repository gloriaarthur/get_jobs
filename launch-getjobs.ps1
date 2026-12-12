# 启动 Get Jobs（工作无忧）
# 若服务已在运行，直接打开管理面板；否则后台启动服务并等待就绪后再打开面板。
# 内部用 .NET ProcessStartInfo 启动，避免 cmd/PowerShell 对含空格路径的参数拆分。
$ErrorActionPreference = 'SilentlyContinue'

$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$panelUrl = 'http://localhost:6866'
$healthUrl = 'http://localhost:9527/actuator/health'
$logFile = Join-Path $projectDir 'bootrun.log'
$startScript = Join-Path $projectDir 'start-local.ps1'
$powershellExe = Join-Path $PSHOME 'powershell.exe'

function Test-AppRunning {
    try {
        $resp = Invoke-WebRequest -Uri $healthUrl -UseBasicParsing -TimeoutSec 3
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

if (Test-AppRunning) {
    Write-Host 'Get Jobs 已在运行，打开管理面板...'
    Start-Process $panelUrl
    exit 0
}

Write-Host '正在启动 Get Jobs，首次启动需要几十秒...' -ForegroundColor Cyan

# start-local.ps1 会自动定位 ~/.gradle/jdks 下的 JDK 21 并设置好环境变量
# 这里交给 cmd 做一次操作系统级别的重定向：子进程的 stdout/stderr 由系统直接写进日志文件，
# 边跑边写、随时可以 tail。
# 原来用 Start-Job + ReadToEnd() 缓冲，必须等子进程退出才写文件，
# 而服务是常驻的、脚本在就绪后立刻 exit 0，结果"启动超时请查看日志"时给的是空文件。
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = 'C:\Windows\System32\cmd.exe'
$psi.Arguments = '/c chcp 65001 >nul & "' + $powershellExe + '" -NoProfile -ExecutionPolicy Bypass -File "' + $startScript + '" > "' + $logFile + '" 2>&1'
$psi.WorkingDirectory = $projectDir
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true

[System.Diagnostics.Process]::Start($psi) | Out-Null

# 等待服务就绪（最多等待 240 秒）
$deadline = (Get-Date).AddSeconds(240)
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 3
    if (Test-AppRunning) {
        Write-Host '启动成功，正在打开管理面板...' -ForegroundColor Green
        Start-Process $panelUrl
        exit 0
    }
}

Write-Host ('启动超时，请查看日志: ' + $logFile) -ForegroundColor Red
exit 1
