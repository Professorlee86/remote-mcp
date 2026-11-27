@echo off
chcp 65001 >nul
echo 正在停止串口 MCP 和 EasyTier 进程...
taskkill /IM easytier-core.exe /F >nul 2>&1
taskkill /IM serial_mcp.exe /F >nul 2>&1

echo 正在清理临时防火墙规则 SwitchConsoleMCP...
netsh advfirewall firewall delete rule name="SwitchConsoleMCP" >nul 2>&1

echo 清理完成。
pause
