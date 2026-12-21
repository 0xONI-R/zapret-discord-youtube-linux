#!/usr/bin/env bash
# Стратегии Flowseal (*.bat) -> аргументы nfqws2 и порты для nftables

# ---------------------------------------------------------------------------
# Пользовательские списки (аналог load_user_lists из service.bat)
# ---------------------------------------------------------------------------
ensure_user_lists() {
    mkdir -p "$LISTS_DIR"
    if [ ! -e "$LISTS_DIR/ipset-exclude-user.txt" ]; then
        echo "203.0.113.113/32" >"$LISTS_DIR/ipset-exclude-user.txt"
    fi
    if [ ! -e "$LISTS_DIR/list-general-user.txt" ]; then
        printf '%s\n' "# Never leave this file empty" "domain.example.abc" >"$LISTS_DIR/list-general-user.txt"
    fi
    if [ ! -e "$LISTS_DIR/list-exclude-user.txt" ]; then
        echo "domain.example.abc" >"$LISTS_DIR/list-exclude-user.txt"
    fi
}

# ---------------------------------------------------------------------------
# Game filter (аналог game_switch_status из service.bat)
# ---------------------------------------------------------------------------
validate_port_range() {
    [[ "$1" =~ ^[0-9]+([-,][0-9]+)*$ ]]
}

gamefilter_values() {
    local mode="disabled" tcp_range="1024-65535" udp_range="1024-65535"
    local tcp="12" udp="12"
    local f="$UTILS_DIR/game_filter.enabled"
    if [ -f "$f" ]; then
        local line k v
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            [[ "$line" == *=* ]] || line="mode=${line}"
            k="${line%%=*}"; v="${line#*=}"
            k="${k,,}"; k="${k//[[:space:]]/}"
            v="${v#"${v%%[![:space:]]*}"}"
            case "$k" in
                mode) [ -n "$v" ] && mode="${v,,}" ;;
                tcp)  validate_port_range "$v" && tcp_range="$v" ;;
                udp)  validate_port_range "$v" && udp_range="$v" ;;
            esac
        done <"$f"
    fi
    case "$mode" in
        all) tcp="$tcp_range"; udp="$udp_range" ;;
        tcp) tcp="$tcp_range"; udp="12" ;;
        udp) tcp="12";         udp="$udp_range" ;;
        *)   tcp="12";         udp="12" ;;
    esac
    echo "$tcp $udp"
}

gamefilter_status_text() {
    local f="$UTILS_DIR/game_filter.enabled"
    if [ -f "$f" ]; then
        echo "состояние ($f):"
        cat "$f"
    else
        echo "game filter выключен (файл $f отсутствует)"
    fi
}

# ---------------------------------------------------------------------------
# YouTube WS (аналог youtube_ws_status из service.bat)
# ---------------------------------------------------------------------------
youtube_ws_values() {
    local mode="" f="$UTILS_DIR/youtube_ws.enabled"
    if [ -f "$f" ]; then
        mode="$(grep -i -E '^mode=[a-z0-9-]+$' "$f" | tail -1 | cut -d= -f2)"
    else
        mode="ws-disorder"
        mkdir -p "$UTILS_DIR"
        echo "mode=$mode" >"$f"
    fi
    [ -n "$mode" ] || mode="ws-disorder"

    local actions="" extra=""
    case "$mode" in
        disabled)      YTWS_OPTIONS=""; YTWS_PROFILE=""; return 0 ;;
        ws-fake)       actions="--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 --lua-desync=multidisorder:pos=1,midsld:ip_id=zero"
                       extra="--blob=gz:0x00000000" ;;
        ws-disorder)   actions="--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero" ;;
        ws-disorder2)  actions="--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero" ;;
        *)             warn "Неизвестный режим youtube_ws: '$mode', выключаю Youtube WS"
                       YTWS_OPTIONS=""; YTWS_PROFILE=""; return 0 ;;
    esac

    YTWS_OPTIONS="--ipcache-hostname=1 --lua-init=@${LUA_DIR}/wssize-retry.lua"
    [ -n "$extra" ] && YTWS_OPTIONS="$YTWS_OPTIONS $extra"
    YTWS_PROFILE="--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --lua-desync=wssize_first_retry --lua-desync=wssize_fixer:wsize=1:scale=1 --payload=tls_client_hello $actions --new"
    return 0
}

youtube_ws_show() {
    local f="$UTILS_DIR/youtube_ws.enabled"
    if [ -f "$f" ]; then
        echo "youtube-ws: $(tr -d '\r' <"$f")"
    else
        echo "youtube-ws: файл $f отсутствует (будет создан со значением по умолчанию ws-disorder)"
    fi
}

# ---------------------------------------------------------------------------
# Разбиение строки bat на аргументы с учётом двойных кавычек
# ---------------------------------------------------------------------------
split_args() {
    local s="$1"
    local cur="" inq=0 i c
    SPLIT=()
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        if [ "$c" = '"' ]; then
            inq=$((1 - inq))
            continue
        fi
        if [ "$c" = " " ] && [ "$inq" -eq 0 ]; then
            [ -n "$cur" ] && { SPLIT+=("$cur"); cur=""; }
            continue
        fi
        cur+="$c"
    done
    [ -n "$cur" ] && SPLIT+=("$cur")
    return 0
}

# ---------------------------------------------------------------------------
# Поиск стратегии по имени (fuzzy)
# ---------------------------------------------------------------------------
strategy_list_files() {
    local f
    for f in "$ROOT_DIR"/*.bat; do
        [ -e "$f" ] || continue
        [ "$(basename "$f")" = "service.bat" ] && continue
        basename "$f"
    done
}

strategy_resolve() {
    local q="$1"
    local f b
    # точное совпадение
    if [ -f "$ROOT_DIR/$q" ]; then echo "$ROOT_DIR/$q"; return 0; fi
    if [ -f "$ROOT_DIR/$q.bat" ]; then echo "$ROOT_DIR/$q.bat"; return 0; fi
    # без учёта регистра
    while IFS= read -r b; do
        if [ "${b,,}" = "${q,,}" ] || [ "${b,,}.bat" = "${q,,}" ]; then
            echo "$ROOT_DIR/$b"; return 0
        fi
    done < <(strategy_list_files)
    # по вхождению
    local found=()
    while IFS= read -r b; do
        if [[ "${b,,}" == *"${q,,}"* ]]; then
            found+=("$b")
        fi
    done < <(strategy_list_files)
    if [ "${#found[@]}" -eq 1 ]; then echo "$ROOT_DIR/${found[0]}"; return 0; fi
    if [ "${#found[@]}" -gt 1 ]; then
        die "Неоднозначное имя стратегии '$q': ${found[*]}"
    fi
    die "Стратегия '$q' не найдена (см. service.sh strategy list)"
}

# ---------------------------------------------------------------------------
# Главное: преобразование .bat в аргументы nfqws2
# Результат: NFQWS_ARGS (массив, без глобальных --qnum/--fwmark),
#            WF_TCP, WF_UDP (порты из --wf-*-out), STRATEGY_FILE
# ---------------------------------------------------------------------------
strategy_parse() {
    local bat="$1"
    [ -f "$bat" ] || die "Файл стратегии не найден: $bat"
    STRATEGY_FILE="$bat"

    ensure_user_lists
    local gf_tcp gf_udp
    read -r gf_tcp gf_udp < <(gamefilter_values)
    youtube_ws_values

    local base_name line="" buf="" raw
    base_name="$(basename "$bat")"
    while IFS= read -r raw || [ -n "$raw" ]; do
        raw="${raw%$'\r'}"
        if [ -n "$buf" ] && [ -z "${raw//[[:space:]]/}" ]; then
            continue   # пустые строки внутри продолжения строки bat
        fi
        if [[ "$raw" =~ \^[[:space:]]*$ ]]; then
            buf+="${raw%^*}"
        else
            if [[ "${buf}${raw}" == *winws2* ]]; then
                line="${buf}${raw}"
                break
            fi
            buf=""
        fi
    done <"$bat"
    [ -n "$line" ] || die "В файле стратегии не найдена строка запуска winws2: $bat"

    # подстановка переменных Flowseal
    line="${line//\%~dp0/$ROOT_DIR/}"
    line="${line//\%~n0/$base_name}"
    line="${line//\%BIN\%/$BIN_DIR/}"
    line="${line//\%LISTS\%/$LISTS_DIR/}"
    line="${line//\%LUA\%/$LUA_DIR/}"
    line="${line//\%GameFilterTCP\%/$gf_tcp}"
    line="${line//\%GameFilterUDP\%/$gf_udp}"
    line="${line//\%YoutubeWSOptions\%/$YTWS_OPTIONS}"
    line="${line//\%YoutubeWSProfile\%/$YTWS_PROFILE}"
    line="${line//\\//}"
    local leftovers
    leftovers="$(grep -o '%[A-Za-z][A-Za-z]*%' <<<"$line" | sort -u | tr '\n' ' ')"
    if [ -n "$leftovers" ]; then
        warn "В стратегии остались неподставленные переменные: $leftovers"
    fi

    split_args "$line"
    local -a toks=("${SPLIT[@]}")
    local i idx=-1
    for ((i = 0; i < ${#toks[@]}; i++)); do
        if [[ "${toks[i]}" == *winws2* ]]; then idx=$i; break; fi
    done
    [ "$idx" -ge 0 ] || die "Не удалось разобрать строку запуска: $bat"

    NFQWS_ARGS=()
    WF_TCP=""
    WF_UDP=""
    local t
    for ((i = idx + 1; i < ${#toks[@]}; i++)); do
        t="${toks[i]}"
        case "$t" in
            --wf-tcp-out=*) WF_TCP="${t#*=}" ;;
            --wf-udp-out=*) WF_UDP="${t#*=}" ;;
            --wf-*)         : ;;   # --wf-tcp-empty и прочие фильтры WinDivert в Linux не нужны
            --chdir*)       : ;;
            *)              NFQWS_ARGS+=("$t") ;;
        esac
    done
    [ "${#NFQWS_ARGS[@]}" -gt 0 ] || die "Пустой список аргументов для nfqws2"
    return 0
}
