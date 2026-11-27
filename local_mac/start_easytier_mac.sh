#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ET_IP="10.126.126.1"
ET_NAME="CHANGE_ME_NET_NAME"
ET_SECRET="CHANGE_ME_NET_SECRET"
ET_PEER="tcp://public.easytier.top:11010"

EASYTIER_BIN=""
if [[ -x "${SCRIPT_DIR}/easytier-core" ]]; then
  EASYTIER_BIN="${SCRIPT_DIR}/easytier-core"
elif command -v easytier-core >/dev/null 2>&1; then
  EASYTIER_BIN="$(command -v easytier-core)"
else
  echo "未找到 easytier-core。"
  echo "请从 https://github.com/EasyTier/EasyTier/releases 下载 macOS ARM64 版本 (easytier-macos-aarch64-*.zip)，"
  echo "解压后将 easytier-core（及同目录 easytier-cli）放到："
  echo "  ${SCRIPT_DIR}/"
  echo "并执行: chmod +x ${SCRIPT_DIR}/easytier-core ${SCRIPT_DIR}/easytier-cli"
  exit 1
fi

echo "正在启动本机 Mac EasyTier (虚拟 IP: ${ET_IP})..."
echo "按 Ctrl+C 可随时断开组网。"
exec sudo "${EASYTIER_BIN}" \
  -i "${ET_IP}" \
  --network-name "${ET_NAME}" \
  --network-secret "${ET_SECRET}" \
  -p "${ET_PEER}"
