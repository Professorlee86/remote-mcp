"""Remote switch serial console MCP server (HTTP + stdio)."""

from __future__ import annotations

import argparse
import hmac
import json
import os
import re
import sys
import threading
import time
from datetime import datetime
from pathlib import Path
from typing import Any

import serial
import serial.tools.list_ports
import uvicorn
from mcp.server.mcpserver import MCPServer
from mcp.server.transport_security import TransportSecuritySettings

DANGEROUS_PATTERNS = (
    r"\breboot\b",
    r"\breload\b",
    r"\berase\b",
    r"\breset\s+saved-configuration\b",
    r"\bformat\b",
    r"\bwrite\s+erase\b",
)

CONTROL_KEYS: dict[str, bytes] = {
    "ctrl_c": b"\x03",
    "ctrl_z": b"\x1a",
    "space": b" ",
    "enter": b"\r",
    "q": b"q",
}

mcp = MCPServer("switch-console")

_lock = threading.Lock()
_ser: serial.Serial | None = None
_log_path: Path


def _default_base_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parent


def _log(direction: str, text: str) -> None:
    ts = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    _log_path.parent.mkdir(parents=True, exist_ok=True)
    with _log_path.open("a", encoding="utf-8") as f:
        f.write(f"[{ts}] {direction}: {text!r}\n")


def _read_until_idle(
    ser: serial.Serial, idle_sec: float = 0.6, max_sec: float = 5.0
) -> str:
    """Read serial output until quiet for idle_sec or max_sec elapses."""
    buf = bytearray()
    start = time.monotonic()
    last_rx = start
    while time.monotonic() - start < max_sec:
        waiting = ser.in_waiting
        if waiting > 0:
            buf.extend(ser.read(waiting))
            last_rx = time.monotonic()
        else:
            if buf and (time.monotonic() - last_rx >= idle_sec):
                break
            time.sleep(0.05)
    text = buf.decode("utf-8", errors="replace").replace("\x00", "")
    if text:
        _log("RX", text)
    return text


def _require_open_serial() -> serial.Serial:
    if not _ser or not _ser.is_open:
        raise RuntimeError("串口未打开，请先调用 serial_open。")
    return _ser


@mcp.tool()
def list_serial_ports() -> str:
    """列出当前电脑上可用的串口（COM 口 / ttyUSB）。"""
    ports = serial.tools.list_ports.comports()
    if not ports:
        return "未检测到任何串口设备，请检查 Console 线驱动或连接。"
    return "\n".join(f"{p.device} - {p.description} ({p.hwid})" for p in ports)


@mcp.tool()
def serial_open(port: str, baudrate: int = 9600) -> str:
    """打开指定串口并唤醒交换机提示符。打开前需先关闭 SecureCRT/PuTTY 等占用串口的软件。"""
    global _ser
    with _lock:
        if _ser and _ser.is_open:
            _ser.close()
        _ser = serial.Serial(
            port=port,
            baudrate=baudrate,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=0.2,
        )
        _ser.write(b"\r")
        _ser.flush()
        _log("OPEN", f"{port}@{baudrate}")
        output = _read_until_idle(_ser, idle_sec=0.8, max_sec=3.0)
        return f"已连接 {port} ({baudrate} bps)\n--- 回显 ---\n{output}"


@mcp.tool()
def serial_send(
    command: str,
    wait_seconds: float = 3.0,
    line_delay: float = 0.15,
    allow_dangerous: bool = False,
) -> str:
    """向交换机发送命令并返回回显，多行命令自动逐行限速发送以防 9600bps 丢字符。"""
    with _lock:
        try:
            ser = _require_open_serial()
        except RuntimeError as exc:
            return f"错误：{exc}"

        if not allow_dangerous:
            for pat in DANGEROUS_PATTERNS:
                if re.search(pat, command, re.IGNORECASE):
                    return (
                        f"已拦截高危命令（匹配规则 `{pat}`）。"
                        "请向用户二次确认，确认后传 allow_dangerous=True 再执行。"
                    )

        lines = command.splitlines() or [""]
        for line in lines:
            _log("TX", line)
            ser.write((line + "\r").encode("utf-8"))
            ser.flush()
            time.sleep(line_delay)

        output = _read_until_idle(ser, idle_sec=0.7, max_sec=wait_seconds)
        return output or "(无回显)"


@mcp.tool()
def serial_control(key: str, wait_seconds: float = 1.5) -> str:
    """发送控制键：支持 'ctrl_c'、'ctrl_z'、'space'（翻页）、'enter'、'q'（退出分页）。"""
    payload = CONTROL_KEYS.get(key)
    if payload is None:
        return f"不支持的按键 {key}，可选：{list(CONTROL_KEYS.keys())}"
    with _lock:
        try:
            ser = _require_open_serial()
        except RuntimeError as exc:
            return f"错误：{exc}"
        _log("CTRL", key)
        ser.write(payload)
        ser.flush()
        return _read_until_idle(ser, idle_sec=0.5, max_sec=wait_seconds) or "(无回显)"


@mcp.tool()
def serial_read(wait_seconds: float = 2.0) -> str:
    """不发送命令，只读取串口缓冲区剩余输出（适合长耗时命令或重启日志）。"""
    with _lock:
        try:
            ser = _require_open_serial()
        except RuntimeError as exc:
            return f"错误：{exc}"
        return _read_until_idle(ser, idle_sec=0.6, max_sec=wait_seconds) or "(暂无新输出)"


@mcp.tool()
def serial_close() -> str:
    """关闭串口连接，释放 COM 口。"""
    global _ser
    with _lock:
        if _ser and _ser.is_open:
            _ser.close()
            _log("CLOSE", "closed")
            _ser = None
            return "串口已关闭。"
        return "串口本来就未打开。"


class BearerAuthMiddleware:
    """Lightweight ASGI middleware enforcing Authorization: Bearer <token> on HTTP requests."""

    def __init__(self, app: Any, token: str) -> None:
        self.app = app
        self.expected = f"Bearer {token}".encode("utf-8")

    async def __call__(self, scope: dict[str, Any], receive: Any, send: Any) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        auth_header = b""
        for name, value in scope.get("headers", ()):
            if name.lower() == b"authorization":
                auth_header = value.strip()
                break

        if not hmac.compare_digest(auth_header, self.expected):
            body = json.dumps({"error": "Unauthorized"}).encode("utf-8")
            await send(
                {
                    "type": "http.response.start",
                    "status": 401,
                    "headers": [
                        (b"content-type", b"application/json"),
                        (b"content-length", str(len(body)).encode("ascii")),
                        (b"www-authenticate", b"Bearer"),
                    ],
                }
            )
            await send({"type": "http.response.body", "body": body})
            return

        await self.app(scope, receive, send)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Switch Console Serial MCP Server")
    parser.add_argument(
        "--transport",
        choices=("http", "stdio"),
        default="http",
        help="MCP transport mode (default: http)",
    )
    parser.add_argument("--host", default="0.0.0.0", help="HTTP bind host")
    parser.add_argument("--port", type=int, default=8765, help="HTTP bind port")
    parser.add_argument(
        "--token",
        default=os.environ.get("SWITCH_MCP_TOKEN", ""),
        help="Bearer token for HTTP auth (env: SWITCH_MCP_TOKEN)",
    )
    parser.add_argument(
        "--log-file",
        default=str(_default_base_dir() / "switch_session.log"),
        help="Session audit log path",
    )
    return parser.parse_args()


def main() -> None:
    global _log_path
    args = parse_args()
    _log_path = Path(args.log_file).expanduser().resolve()

    if args.transport == "stdio":
        mcp.run(transport="stdio")
        return

    app: Any = mcp.streamable_http_app(
        streamable_http_path="/mcp",
        transport_security=TransportSecuritySettings(
            enable_dns_rebinding_protection=False
        ),
    )
    if args.token:
        app = BearerAuthMiddleware(app, args.token)

    print(
        f"[switch-console] HTTP MCP listening on http://{args.host}:{args.port}/mcp "
        f"(auth={'enabled' if args.token else 'DISABLED'})",
        flush=True,
    )
    uvicorn.run(app, host=args.host, port=args.port)


if __name__ == "__main__":
    main()
