#!/usr/bin/env bash
# nftables: перехват трафика в NFQUEUE (схема POSTNAT из документации zapret2)

resolve_iface() {
    if [ -z "$CFG_INTERFACE" ] || [ "$CFG_INTERFACE" = "auto" ]; then
        # без раннего exit: при set -o pipefail awk не должен рвать pipe (SIGPIPE)
        ip route show default 2>/dev/null | awk '
            { for (i = 1; i <= NF; i++) if ($i == "dev" && out == "") out = $(i + 1) }
            END { if (out != "") print out }
        '
    else
        echo "$CFG_INTERFACE"
    fi
}

nft_down() {
    nft delete table inet zapretdyl 2>/dev/null || true
    rm -f "$RUN_IFACE_FILE"
}

# Генерирует текст правил nftables в stdout. Использует CFG_*, WF_TCP, WF_UDP
nft_render_rules() {
    local iface="$1"
    local mark="$CFG_FWMARK" q="$CFG_QNUM" mo="$CFG_MAX_PKT_OUT" mi="$CFG_MAX_PKT_IN"
    local ports_tcp="${WF_TCP//,/ , }" ports_udp="${WF_UDP//,/ , }"

    cat <<EOF
table inet zapretdyl {
    chain postnat {
        type filter hook postrouting priority 101; policy accept;
EOF
    if [ -n "$WF_UDP" ]; then
        echo "        oifname \"$iface\" meta mark and $mark == 0 udp dport { $ports_udp } ct original packets 1-$mo queue num $q bypass"
    fi
    if [ -n "$WF_TCP" ]; then
        echo "        oifname \"$iface\" meta mark and $mark == 0 tcp dport { $ports_tcp } ct original packets 1-$mo queue num $q bypass"
        echo "        oifname \"$iface\" meta mark and $mark == 0 tcp dport { $ports_tcp } tcp flags fin,rst queue num $q bypass"
    fi
    cat <<EOF
    }
    chain pre {
        type filter hook prerouting priority filter; policy accept;
EOF
    if [ -n "$WF_UDP" ]; then
        echo "        iifname \"$iface\" meta mark and $mark == 0 udp sport { $ports_udp } ct reply packets 1-$mi queue num $q bypass"
    fi
    if [ -n "$WF_TCP" ]; then
        echo "        iifname \"$iface\" meta mark and $mark == 0 tcp sport { $ports_tcp } ct reply packets 1-$mi queue num $q bypass"
        echo "        iifname \"$iface\" meta mark and $mark == 0 tcp sport { $ports_tcp } tcp flags & (syn | ack) == (syn | ack) queue num $q bypass"
        echo "        iifname \"$iface\" meta mark and $mark == 0 tcp sport { $ports_tcp } tcp flags fin,rst queue num $q bypass"
    fi
    cat <<EOF
    }
    chain predefrag {
        type filter hook output priority -401; policy accept;
        meta mark & $mark != 0 notrack
    }
}
EOF
}

# nft_apply: использует CFG_*, WF_TCP, WF_UDP
nft_apply() {
    local iface
    iface="$(resolve_iface)"
    [ -n "$iface" ] || die "Не удалось определить интерфейс (нет default route?)"
    ip link show "$iface" >/dev/null 2>&1 || die "Интерфейс '$iface' не существует"
    [ -n "$WF_TCP$WF_UDP" ] || die "Стратегия не задала порты (--wf-tcp-out/--wf-udp-out)"

    # conntrack должен терпеть «странные» seq/ack от desync-техник
    sysctl -qw net.netfilter.nf_conntrack_tcp_be_liberal=1 2>/dev/null || true

    nft delete table inet zapretdyl 2>/dev/null || true

    local rules
    rules="$(mktemp)"
    nft_render_rules "$iface" >"$rules"
    if ! nft -f "$rules"; then
        rm -f "$rules"
        die "nftables не принял правила"
    fi
    rm -f "$rules"
    echo "$iface" >"$RUN_IFACE_FILE"
    log "nftables: интерфейс $iface, TCP={${WF_TCP}} UDP={${WF_UDP}} queue=$CFG_QNUM mark=$CFG_FWMARK"
}

nft_status() {
    nft list table inet zapretdyl 2>/dev/null || echo "таблица inet zapretdyl отсутствует"
}
