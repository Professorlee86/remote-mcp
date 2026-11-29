# Requires PowerShell 5.1+ (Run as Administrator)
$ErrorActionPreference = "Stop"

$EtIp = if ($env:ET_IP) { $env:ET_IP } else { "10.126.126.2" }
$EtName = $env:ET_NAME
$EtSecret = $env:ET_SECRET
$McpToken = $env:MCP_TOKEN
$McpPort = if ($env:MCP_PORT) { $env:MCP_PORT } else { "8765" }
$EtPeer = if ($env:ET_PEER) { $env:ET_PEER } else { "tcp://public.easytier.top:11010" }

if (-not $EtName -or -not $EtSecret -or -not $McpToken) {
    Write-Host "[错误] 请先设置环境变量 ET_NAME、ET_SECRET、MCP_TOKEN" -ForegroundColor Red
    exit 1
}

$WorkDir = Join-Path $env:TEMP "remote-mcp-win"
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
Set-Location $WorkDir

function Download-WithMirror {
    param([string]$Url, [string]$OutFile)
    $Mirrors = @(
        "https://ghfast.top/$Url",
        "https://gh-proxy.com/$Url",
        $Url
    )
    foreach ($u in $Mirrors) {
        try {
            Write-Host "  -> 下载: $u" -ForegroundColor DarkGray
            Invoke-WebRequest -Uri $u -OutFile $OutFile -UseBasicParsing -TimeoutSec 30
            if (Test-Path $OutFile) { return }
        } catch {
            Write-Host "  -> 节点失败，切换下一个..." -ForegroundColor Yellow
        }
    }
    throw "下载失败: $Url"
}

Write-Host "[1/4] 下载 serial_mcp.py..." -ForegroundColor Cyan
Download-WithMirror -Url "https://raw.githubusercontent.com/Professorlee86/remote-mcp/main/remote_win/serial_mcp.py" -OutFile (Join-Path $WorkDir "serial_mcp.py")

$EtExe = Join-Path $WorkDir "easytier-core.exe"
if (-not (Test-Path $EtExe)) {
    Write-Host "[2/4] 下载 EasyTier Windows 版..." -ForegroundColor Cyan
    $EtZip = Join-Path $WorkDir "easytier.zip"
    # 使用固定稳定版本，避免 API 限流
    $EtUrl = "https://github.com/EasyTier/EasyTier/releases/download/v2.2.4/easytier-windows-x86_64-v2.2.4.zip"
    Download-WithMirror -Url $EtUrl -OutFile $EtZip
    Expand-Archive -Path $EtZip -DestinationPath $WorkDir -Force
    $Found = Get-ChildItem -Path $WorkDir -Recurse -Filter "easytier-core.exe" | Select-Object -First 1
    if (-not $Found) { throw "解压后未找到 easytier-core.exe" }
    if ($Found.DirectoryName -ne $WorkDir) {
        Copy-Item (Join-Path $Found.DirectoryName "*") $WorkDir -Force
    }
    Remove-Item $EtZip -Force -ErrorAction SilentlyContinue
}

$UvExe = Join-Path $WorkDir "uv.exe"
$HasPython = $null -ne (Get-Command python -ErrorAction SilentlyContinue)
if (-not $HasPython -and -not (Test-Path $UvExe)) {
    Write-Host "[3/4] 下载免安装 uv (用于自动运行 Python 环境)..." -ForegroundColor Cyan
    $UvZip = Join-Path $WorkDir "uv.zip"
    $UvUrl = "https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip"
    Download-WithMirror -Url $UvUrl -OutFile $UvZip
    Expand-Archive -Path $UvZip -DestinationPath $WorkDir -Force
    Remove-Item $UvZip -Force -ErrorAction SilentlyContinue
}

Write-Host "[4/4] 放行防火墙并启动服务..." -ForegroundColor Cyan
netsh advfirewall firewall delete rule name="SwitchConsoleMCP" 2>$null | Out-Null
netsh advfirewall firewall add rule name="SwitchConsoleMCP" dir=in action=allow protocol=TCP localport=$McpPort | Out-Null

$env:UV_INDEX_URL = "https://pypi.tuna.tsinghua.edu.cn/simple"
$env:UV_PYTHON_INSTALL_MIRROR = "https://ghfast.top/https://github.com/astral-sh/python-build-standalone/releases/download"

if (Test-Path $UvExe) {
    Start-Process -FilePath $UvExe -ArgumentList "run --python 3.12 --with `"mcp>=2,<3`" --with pyserial --with uvicorn python serial_mcp.py --host 0.0.0.0 --port $McpPort --token `"$McpToken`"" -WorkingDirectory $WorkDir
} else {
    python -m pip install -q -i https://pypi.tuna.tsinghua.edu.cn/simple "mcp>=2,<3" pyserial uvicorn
    Start-Process -FilePath "python" -ArgumentList "serial_mcp.py --host 0.0.0.0 --port $McpPort --token `"$McpToken`"" -WorkingDirectory $WorkDir
}

Start-Sleep -Seconds 3
Write-Host ""
Write-Host "已启动！正在连接 EasyTier ($EtIp)..." -ForegroundColor Green
Write-Host "调试完成后按 Ctrl+C 停止，并可关闭串口窗口。" -ForegroundColor Yellow
& $EtExe -i $EtIp --network-name $EtName --network-secret $EtSecret -p $EtPeer
