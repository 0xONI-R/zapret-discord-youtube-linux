#!/usr/bin/env bash
# conf.env — конфигурация запуска

# Значения по умолчанию
CFG_INTERFACE="auto"
CFG_STRATEGY="general (FAKE TLS AUTO).bat"
CFG_QNUM="200"
CFG_FWMARK="0x40000000"
CFG_MAX_PKT_OUT="12"
CFG_MAX_PKT_IN="12"
CFG_IPSET_MODE="loaded"

cfg_defaults_file() {
    if ! cat >"$CONF_FILE" <<EOF
# Конфигурация zapret-discord-youtube-linux
interface=$CFG_INTERFACE
strategy=$CFG_STRATEGY
qnum=$CFG_QNUM
fwmark=$CFG_FWMARK
max_pkt_out=$CFG_MAX_PKT_OUT
max_pkt_in=$CFG_MAX_PKT_IN
ipset_mode=$CFG_IPSET_MODE
EOF
    then
        warn "не удалось создать $CONF_FILE"
        return 1
    fi
}

cfg_load() {
    if [ ! -f "$CONF_FILE" ]; then
        cfg_defaults_file || die "не удалось создать конфигурацию $CONF_FILE"
    fi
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
            ipset_mode)  CFG_IPSET_MODE="$v" ;;
        esac
    done <"$CONF_FILE"
    case "$CFG_IPSET_MODE" in
        loaded|none|any) ;;
        *) CFG_IPSET_MODE="loaded" ;;
    esac
}

# cfg_set <key> <value> — атомарно меняет значение в conf.env
# Возвращает 0 при успехе и 1 с диагностикой при любой ошибке чтения/записи.
cfg_set() {
    local key="${1:-}" value="${2-}"
    [ -n "$key" ] || { warn "cfg_set: не указан ключ"; return 1; }
    if [ ! -f "$CONF_FILE" ]; then
        cfg_defaults_file || return 1
    fi
    if [ ! -r "$CONF_FILE" ]; then
        warn "cfg_set: нет прав на чтение $CONF_FILE"
        return 1
    fi
    local tmp
    tmp="$(mktemp 2>/dev/null)" || { warn "cfg_set: не удалось создать временный файл"; return 1; }
    local line k found=0
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        k="${line%%=*}"
        if [[ "$line" == *=* ]] && [ "${k//[[:space:]]/}" = "$key" ]; then
            if ! printf '%s=%s\n' "$key" "$value" >>"$tmp"; then
                warn "cfg_set: ошибка записи во временный файл $tmp"
                rm -f "$tmp"
                return 1
            fi
            found=1
        else
            if ! printf '%s\n' "$line" >>"$tmp"; then
                warn "cfg_set: ошибка записи во временный файл $tmp"
                rm -f "$tmp"
                return 1
            fi
        fi
    done <"$CONF_FILE"
    if [ "$found" -eq 0 ]; then
        if ! printf '%s=%s\n' "$key" "$value" >>"$tmp"; then
            warn "cfg_set: ошибка записи во временный файл $tmp"
            rm -f "$tmp"
            return 1
        fi
    fi
    if ! mv -f "$tmp" "$CONF_FILE" 2>/dev/null; then
        warn "cfg_set: не удалось обновить $CONF_FILE (нет прав на запись?)"
        rm -f "$tmp"
        return 1
    fi
    return 0
}
