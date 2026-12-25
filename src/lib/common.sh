#!/usr/bin/env bash
# Общие функции и пути

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONF_FILE="$ROOT_DIR/conf.env"
LISTS_DIR="$ROOT_DIR/lists"
LUA_DIR="$ROOT_DIR/lua"
BIN_DIR="$ROOT_DIR/bin"
UTILS_DIR="$ROOT_DIR/utils"

UNIT_NAME="zapret-discord-youtube-linux"
UNIT_FILE="/etc/systemd/system/${UNIT_NAME}.service"
NFT_TABLE="inet zapretdyl"
RUN_IFACE_FILE="/run/zapret-dyl.iface"
# прежнее значение net.netfilter.nf_conntrack_tcp_be_liberal (для восстановления)
RUN_CT_FILE="/run/zapret-dyl.conntrack_be_liberal"

log()  { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
warn() { printf '[%s] ВНИМАНИЕ: %s\n' "$(date '+%F %T')" "$*" >&2; }
die()  { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

need_root() {
    [ "$(id -u)" -eq 0 ] || die "нужен root (sudo $0 $*)"
}

nfqws2_bin() {
    local arch
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64)   echo "$BIN_DIR/linux-x86_64/nfqws2" ;;
        aarch64|arm64)  echo "$BIN_DIR/linux-arm64/nfqws2" ;;
        armv7*|armv6*)  echo "$BIN_DIR/linux-arm/nfqws2" ;;
        i?86)           echo "$BIN_DIR/linux-x86/nfqws2" ;;
        *) die "Неподдерживаемая архитектура: $arch" ;;
    esac
}
