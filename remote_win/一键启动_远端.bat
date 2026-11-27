@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion
cd /d "%~dp0"

set "ET_IP=10.126.126.2"
set "ET_NAME=CHANGE_ME_NET_NAME"
set "ET_SECRET=CHANGE_ME_NET_SECRET"
set "ET_PEER=tcp://public.easytier.top:11010"
set "MCP_PORT=8765"
set "MCP_TOKEN=CHANGE_ME_MCP_TOKEN"

net session >nul 2>&1
if errorlevel 1 (
    echo [提示] 当前不是管理员权限，虚拟网卡和防火墙规则可能失败。
    echo        建议右键本脚本选择“以管理员身份运行”。
    echo.
)

if not exist "easytier-core.exe" (
    echo [错误] 未在当前目录找到 easytier-core.exe
    echo        请从 https://github.com/EasyTier/EasyTier/releases 下载 Windows x86_64 压缩包，
    echo        将 easytier-core.exe 和 wintun.dll 解压到当前目录后重试。
    pause
    exit /b 1
)

echo [1/3] 放行 Windows 防火墙 TCP %MCP_PORT% 端口...
netsh advfirewall firewall delete rule name="SwitchConsoleMCP" >nul 2>&1
netsh advfirewall firewall add rule name="SwitchConsoleMCP" dir=in action=allow protocol=TCP localport=%MCP_PORT% >nul

echo [2/3] 启动串口 MCP 服务 (0.0.0.0:%MCP_PORT%/mcp)...
if exist "serial_mcp.exe" (
    start "Switch-Serial-MCP" "%~dp0serial_mcp.exe" --host 0.0.0.0 --port %MCP_PORT% --token "%MCP_TOKEN%"
) else (
    where python >nul 2>&1
    if errorlevel 1 (
        echo [错误] 当前目录没有 serial_mcp.exe，系统也未安装 python。
        echo        请先在有 Python 的电脑运行“打包成exe.bat”，或在此电脑安装 Python 后 pip install -r ..\requirements.txt
        pause
        exit /b 1
    )
    start "Switch-Serial-MCP" python "%~dp0serial_mcp.py" --host 0.0.0.0 --port %MCP_PORT% --token "%MCP_TOKEN%"
)

timeout /t 2 /nobreak >nul

echo [3/3] 启动 EasyTier 加密组网 (虚拟IP: %ET_IP%)...
echo       测试完成后直接关闭窗口，并可运行“停止并清理防火墙.bat”。
echo.
easytier-core.exe -i %ET_IP% --network-name %ET_NAME% --network-secret %ET_SECRET% -p %ET_PEER%

pause
