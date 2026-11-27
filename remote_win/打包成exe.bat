@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo [1/2] 安装打包依赖 (mcp, pyserial, uvicorn, pyinstaller)...
python -m pip install -U "mcp>=2.0.0,<3.0.0" pyserial uvicorn pyinstaller
if errorlevel 1 (
    echo [错误] 依赖安装失败，请检查 Python 3.10+ 和网络。
    pause
    exit /b 1
)

echo [2/2] 打包单文件 serial_mcp.exe...
python -m PyInstaller --noconfirm --onefile --name serial_mcp ^
  --collect-all mcp ^
  --hidden-import uvicorn.logging ^
  --hidden-import uvicorn.loops.auto ^
  --hidden-import uvicorn.protocols.http.auto ^
  --hidden-import uvicorn.lifespan.on ^
  serial_mcp.py

if errorlevel 1 (
    echo [错误] PyInstaller 打包失败。
    pause
    exit /b 1
)

copy /Y "dist\serial_mcp.exe" "serial_mcp.exe" >nul
echo.
echo [完成] 已生成: %~dp0serial_mcp.exe
echo        可连同 easytier-core.exe、wintun.dll、一键启动_远端.bat、停止并清理防火墙.bat 一起发给远端电脑。
pause
