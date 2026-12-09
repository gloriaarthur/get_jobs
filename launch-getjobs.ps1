# 启动 Get Jobs（工作无忧）
# 若服务已在运行，直接打开管理面板；否则后台启动服务并等待就绪后再打开面板。
# 内部用 .NET ProcessStartInfo 启动，避免 cmd/PowerShell 对含空格路径的参数拆分。
$ErrorActionPreference = 'SilentlyContinue'

$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$panelUrl = 'http://localhost:6866'
$healthUrl = 'http://localhost:9527/actuator/health'
$logFile = Join-Path $projectDir 'bootrun.log'
$startScript = Join-Path $projectDir 'start-local.ps1'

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
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
$psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $startScript + '"'
$psi.WorkingDirectory = $projectDir
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true

$proc = [System.Diagnostics.Process]::Start($psi)

# 异步把子进程输出落到日志文件（事件回调在脚本退出时不触发，所以用独立后台任务写）
$logTask = Start-Job -ScriptBlock {
    param($p, $logPath)
    $o = $p.StandardOutput.ReadToEnd()
    $e = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    [System.IO.File]::WriteAllText($logPath, $o + [Environment]::NewLine + $e, (New-Object System.Text.UTF8Encoding($false)))
} -ArgumentList $proc, $logFile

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
