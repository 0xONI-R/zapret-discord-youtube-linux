#!/usr/bin/env bash
# conf.env — конфигурация запуска

# Значения по умолчанию
CFG_INTERFACE="auto"
CFG_STRATEGY="general (FAKE TLS AUTO).bat"
CFG_QNUM="200"
CFG_FWMARK="0x40000000"
CFG_MAX_PKT_OUT="12"
CFG_MAX_PKT_IN="12"

cfg_defaults_file() {
    cat >"$CONF_FILE" <<EOF
# Конфигурация zapret-discord-youtube-linux
interface=$CFG_INTERFACE
strategy=$CFG_STRATEGY
qnum=$CFG_QNUM
fwmark=$CFG_FWMARK
max_pkt_out=$CFG_MAX_PKT_OUT
max_pkt_in=$CFG_MAX_PKT_IN
EOF
}

cfg_load() {
    [ -f "$CONF_FILE" ] || cfg_defaults_file
    local line k v
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" == *=* ]] || continue
        k="${line%%=*}"
        v="${line#*=}"
        # trim
        k="${k//[[:space:]]/}"
        case "$k" in
            interface)   CFG_INTERFACE="$v" ;;
            strategy)    CFG_STRATEGY="$v" ;;
            qnum)        CFG_QNUM="$v" ;;
            fwmark)      CFG_FWMARK="$v" ;;
            max_pkt_out) CFG_MAX_PKT_OUT="$v" ;;
            max_pkt_in)  CFG_MAX_PKT_IN="$v" ;;
        esac
    done <"$CONF_FILE"
}

# cfg_set <key> <value> — атомарно меняет значение в conf.env
cfg_set() {
    local key="$1" value="$2"
    [ -f "$CONF_FILE" ] || cfg_defaults_file
    local tmp
    tmp="$(mktemp)"
    local line k found=0
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        k="${line%%=*}"
        if [[ "$line" == *=* ]] && [ "${k//[[:space:]]/}" = "$key" ]; then
            printf '%s=%s\n' "$key" "$value" >>"$tmp"
            found=1
        else
            printf '%s\n' "$line" >>"$tmp"
        fi
    done <"$CONF_FILE"
    if [ "$found" -eq 0 ]; then
        printf '%s=%s\n' "$key" "$value" >>"$tmp"
    fi
    mv "$tmp" "$CONF_FILE"
}
