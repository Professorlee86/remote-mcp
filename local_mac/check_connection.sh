#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMOTE_IP="10.126.126.2"
MCP_PORT="8765"
MCP_TOKEN="CHANGE_ME_MCP_TOKEN"

echo "=== 1. 检查 EasyTier 虚拟内网连通性 (${REMOTE_IP}) ==="
if ! ping -c 2 -W 2000 "${REMOTE_IP}"; then
  echo "[失败] ping ${REMOTE_IP} 不通，请确认："
  echo "  1) 本机已运行 ./start_easytier_mac.sh"
  echo "  2) 远端已运行 一键启动_远端.bat"
  exit 1
fi

echo
echo "=== 2. 查看组网节点状态 (p2p / relay) ==="
if [[ -x "${SCRIPT_DIR}/easytier-cli" ]]; then
  "${SCRIPT_DIR}/easytier-cli" peer || true
elif command -v easytier-cli >/dev/null 2>&1; then
  easytier-cli peer || true
else
  echo "(未找到 easytier-cli，跳过节点详情)"
fi

echo
echo "=== 3. 验证远端串口 MCP 接口 (http://${REMOTE_IP}:${MCP_PORT}/mcp) ==="
HTTP_CODE=$(curl -sS -o /tmp/switch_mcp_init.out -w "%{http_code}" --max-time 8 \
  -X POST "http://${REMOTE_IP}:${MCP_PORT}/mcp" \
  -H "Authorization: Bearer ${MCP_TOKEN}" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"check","version":"1.0"}}}' || true)

if [[ "${HTTP_CODE}" == "200" ]]; then
  echo "[成功] MCP 服务响应正常 (HTTP 200)！"
  head -c 300 /tmp/switch_mcp_init.out
  echo
else
  echo "[失败] HTTP 状态码: ${HTTP_CODE}"
  cat /tmp/switch_mcp_init.out 2>/dev/null || true
  echo
  echo "若 ping 通但端口不通，请检查远端 Windows 防火墙是否放行 TCP ${MCP_PORT}，以及 serial_mcp 是否正在运行。"
  exit 1
fi
