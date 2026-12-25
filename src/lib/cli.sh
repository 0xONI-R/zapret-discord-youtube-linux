#!/usr/bin/env bash
# Команды CLI

# ---------------------------------------------------------------------------
systemd_available() { have systemctl && [ -d /run/systemd/system ]; }

# ---- рендер шаблонов packaging/* (подстановка @ROOT@ с экранированием) ------

# Путь внутри systemd unit: в кавычках systemd понимает C-escape (\\, \"),
# спецификаторы % и подстановку $VAR — экранируем всё, что ломает разбор.
systemd_escape_path() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//%/%%}"
    s="${s//\$/\$\$}"
    printf '%s' "$s"
}

# Путь внутри двойных кавычек bash (хук NetworkManager: ROOT="@ROOT@")
sh_escape_dq() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//\$/\\\$}"
    s="${s//\`/\\\`}"
    printf '%s' "$s"
}

# render_packaging <файл из packaging/> <функция экранирования>
# Подстановка через разбор строки, а не ${var//pat/repl}: в bash >= 5.2 при
# включённом patsub_replacement символ & в замене означает совпавший шаблон
# (ломает пути вида "A & B"), а sed-замена ломается на &, # и \.
render_packaging() {
    local tpl="$1" esc_fn="$2" content esc out="" rest
    [ -r "$ROOT_DIR/packaging/$tpl" ] || return 1
    content="$(<"$ROOT_DIR/packaging/$tpl")"
    esc="$("$esc_fn" "$ROOT_DIR")" || return 1
    rest="$content"
    while [[ "$rest" == *@ROOT@* ]]; do
        out+="${rest%%@ROOT@*}$esc"
        rest="${rest#*@ROOT@}"
    done
    printf '%s%s\n' "$out" "$rest"
}

# Проверяет, что nfqws2 с текущей стратегией принимает параметры (--dry-run)
# и может прочитать списки. nfqws2 сбрасывает привилегии (UID 2147483647),
# поэтому каталог установки и родительские каталоги должны быть доступны всем.

# Возвращает самый верхний каталог в пути (начиная с ROOT_DIR и выше),
# закрытый для «других» (нет o+x). Пусто — все каталоги проходимы.
ancestor_other_traverse_blocker() {
    local dir="$1" blocker=""
    while :; do
        if [ -d "$dir" ]; then
            local mode other
            mode="$(stat -c '%a' "$dir" 2>/dev/null || true)"
            if [ -n "$mode" ]; then
                other=$(( 10#$mode % 10 ))
                if [ $(( other & 1 )) -eq 0 ]; then
                    blocker="$dir"
                fi
            fi
        fi
        [ "$dir" = "/" ] && break
        dir="$(dirname "$dir")"
    done
    [ -n "$blocker" ] && echo "$blocker"
    return 0
}

# nfqws2 читает lists/lua/bin уже после сброса привилегий: делаем каталог
# установки проходимым, а подкаталоги — читаемыми. Родительские каталоги
# (например /root) не трогаем — о них сообщает permissions_issue_report.
ensure_install_permissions() {
    chmod a+rx "$ROOT_DIR" 2>/dev/null || warn "не удалось выставить o+rx на $ROOT_DIR"
    local d
    for d in "$LISTS_DIR" "$LUA_DIR" "$BIN_DIR"; do
        [ -d "$d" ] || continue
        chmod -R a+rX "$d" 2>/dev/null || warn "не удалось выставить a+rX на $d"
    done
    chmod a+r "$ROOT_DIR"/*.bat 2>/dev/null || true
    chmod a+rx "$ROOT_DIR/service.sh" 2>/dev/null || true
    local f
    for f in "$BIN_DIR"/linux-*/nfqws2; do
        [ -f "$f" ] || continue
        chmod a+rx "$f" 2>/dev/null || warn "не удалось сделать исполняемым $f"
    done
    return 0
}

# Диагностика: какой каталог мешает nfqws2 прочитать списки. 1 — найден блокер.
permissions_issue_report() {
    local blocker
    blocker="$(ancestor_other_traverse_blocker "$ROOT_DIR")"
    [ -n "$blocker" ] || return 0
    warn "каталог $blocker недоступен для входа другим пользователям (нет o+x)."
    warn "nfqws2 сбрасывает привилегии (UID 2147483647) и не сможет читать $ROOT_DIR/{lists,lua,bin}."
    if [ "$blocker" = "/root" ]; then
        warn "Каталог /root открывать не рекомендуется: перенесите zapret в /opt (например /opt/zapret-discord-youtube-linux)."
    else
        warn "Перенесите zapret в /opt (например /opt/zapret-discord-youtube-linux) или выполните: chmod o+x '$blocker'"
    fi
    return 1
}

nfqws2_dry_run_check() {
    local bin bat out rc=0
    bin="$(nfqws2_bin)"
    [ -x "$bin" ] || { warn "нет бинарника nfqws2: $bin"; return 1; }
    bat="$(strategy_resolve "$CFG_STRATEGY")" || return 1
    strategy_parse "$bat" || return 1

    local -a args=(--qnum="$CFG_QNUM" --fwmark="$CFG_FWMARK" --dry-run)
    [ "${ZAPRET_DEBUG:-0}" = "1" ] && args+=(--debug=1)

    out="$(cd "$ROOT_DIR" && "$bin" "${args[@]}" "${NFQWS_ARGS[@]}" 2>&1)" || rc=$?
    if [ "$rc" -ne 0 ]; then
        warn "nfqws2 --dry-run для стратегии '${bat##*/}' не прошёл (код $rc):"
        local brief
        brief="$(printf '%s\n' "$out" | grep -Ei 'error|denied|cannot|fail|invalid|unknown|unrecognized' | tail -n 5)"
        [ -n "$brief" ] || brief="$(printf '%s\n' "$out" | tail -n 5)"
        printf '%s\n' "$brief" | sed 's/^/  nfqws2: /' >&2
        if printf '%s\n' "$out" | grep -qi 'Permission denied'; then
            warn "nfqws2 сбрасывает привилегии (UID 2147483647) и не может читать файлы списков/стратегий."
            permissions_issue_report || true
        fi
        return 1
    fi
    log "nfqws2 --dry-run: стратегия '${bat##*/}' проверена, параметры корректны"
    return 0
}

cmd_install() {
    need_root "install $*"
    have nft || die "не установлен nftables (apt install nftables)"
    systemd_available || die "systemd не активен"
    have ip || die "нет iproute2"

    if [ ! -f "$CONF_FILE" ]; then
        cfg_defaults_file || die "не удалось создать $CONF_FILE"
    fi
    cfg_load
    ensure_user_lists

    local bin; bin="$(nfqws2_bin)"
    [ -x "$bin" ] || die "нет бинарника nfqws2: $bin"
    [ -x "$ROOT_DIR/service.sh" ] || chmod a+rx "$ROOT_DIR/service.sh"
    ensure_install_permissions

    # не ставим сервис в каталог, из которого nfqws2 не сможет читать списки
    nfqws2_dry_run_check || die "проверка nfqws2 --dry-run не пройдена — установка отменена, сервис не создан"

    if ! render_packaging "$UNIT_NAME.service" systemd_escape_path >"$UNIT_FILE"; then
        die "не удалось записать $UNIT_FILE"
    fi
    chmod 644 "$UNIT_FILE" || die "не удалось выставить права на $UNIT_FILE"
    systemctl daemon-reload || warn "systemctl daemon-reload завершился с ошибкой"
    systemctl enable "$UNIT_NAME" >/dev/null 2>&1 || true

    # интерфейс-автопереключатель (NetworkManager)
    if [ -d /etc/NetworkManager/dispatcher.d ]; then
        if render_packaging 90-zapret-dyl-iface sh_escape_dq >/etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface; then
            chmod 755 /etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface || warn "не удалось выставить права на хук NetworkManager"
        else
            warn "не удалось установить хук NetworkManager"
        fi
    fi

    # ротация лога хука NetworkManager (/var/log/zapret-discord-youtube-linux.log)
    if [ -d /etc/logrotate.d ]; then
        if cp "$ROOT_DIR/packaging/$UNIT_NAME.logrotate" "/etc/logrotate.d/$UNIT_NAME"; then
            chmod 644 "/etc/logrotate.d/$UNIT_NAME" || warn "не удалось выставить права на /etc/logrotate.d/$UNIT_NAME"
        else
            warn "не удалось установить /etc/logrotate.d/$UNIT_NAME (ротация лога не настроена)"
        fi
    else
        warn "нет /etc/logrotate.d — ротация лога хука не настроена"
    fi

    log "Установлено: $UNIT_FILE"
    if [ "${1:-}" != "--no-start" ]; then
        if ! systemctl restart "$UNIT_NAME"; then
            die "не удалось запустить сервис $UNIT_NAME (см. journalctl -u $UNIT_NAME)"
        fi
        sleep 1
        cmd_status
    fi
}

cmd_uninstall() {
    need_root "$@"
    if systemd_available; then
        systemctl disable --now "$UNIT_NAME" >/dev/null 2>&1 || true
    fi
    rm -f "$UNIT_FILE"
    rm -f /etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface
    rm -f "/etc/logrotate.d/$UNIT_NAME"
    systemd_available && systemctl daemon-reload
    nft_down
    log "Сервис, правила nftables, NetworkManager-хук и logrotate-конфиг удалены"
}

cmd_service() {
    need_root "$@"
    local action="$1"
    systemd_available || die "systemd не активен"
    case "$action" in
        start)   systemctl start "$UNIT_NAME" ;;
        stop)    systemctl stop "$UNIT_NAME" ;;
        restart) systemctl restart "$UNIT_NAME" ;;
        *) die "Неизвестное действие: $action" ;;
    esac
    sleep 1
    cmd_status
}

cmd_status() {
    cfg_load
    echo "== конфигурация =="
    cat "$CONF_FILE"
    echo
    echo "== сервис =="
    if systemd_available; then
        systemctl is-active "$UNIT_NAME" 2>/dev/null | sed 's/^/active: /'
        systemctl show -p MainPID --value "$UNIT_NAME" 2>/dev/null | sed 's/^/MainPID: /'
    fi
    pgrep -af nfqws2 || echo "nfqws2 не запущен"
    echo
    echo "== nftables =="
    if nft list table inet zapretdyl >/dev/null 2>&1; then
        echo "интерфейс: $(cat "$RUN_IFACE_FILE" 2>/dev/null || echo '?')"
        nft list chain inet zapretdyl postnat 2>/dev/null | grep -c 'queue' | sed 's/^/правил postnat: /'
        nft list chain inet zapretdyl pre 2>/dev/null | grep -c 'queue' | sed 's/^/правил pre: /'
    else
        echo "таблица inet zapretdyl отсутствует"
    fi
    echo
    youtube_ws_show
}

cmd_logs() {
    if [ "${1:-}" = "-f" ]; then
        journalctl -u "$UNIT_NAME" -f
    else
        journalctl -u "$UNIT_NAME" -n 100 --no-pager
    fi
}

cmd_strategy() {
    local sub="${1:-list}"
    shift || true
    # для set root нужен до чтения/записи conf.env; аргумент сохраняется в подсказке
    if [ "$sub" = set ]; then
        need_root "strategy set ${1:-}"
        [ -n "${1:-}" ] || die "укажите имя стратегии"
    fi
    cfg_load
    case "$sub" in
        list)
            local cur b
            cur="$CFG_STRATEGY"
            echo "Доступные стратегии (${ROOT_DIR}/*.bat):"
            while IFS= read -r b; do
                if [ "$b" = "$cur" ]; then echo "  * $b   <- текущая"; else echo "    $b"; fi
            done < <(strategy_list_files)
            ;;
        current)
            echo "$CFG_STRATEGY"
            ;;
        set)
            local name="${1:-}"
            local bat; bat="$(strategy_resolve "$name")"
            local base; base="$(basename "$bat")"
            cfg_set strategy "$base" || die "не удалось сохранить стратегию в $CONF_FILE"
            log "Стратегия: $base"
            if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
                if systemctl restart "$UNIT_NAME"; then
                    sleep 1
                    cmd_status
                else
                    die "не удалось перезапустить сервис $UNIT_NAME"
                fi
            fi
            ;;
        show)
            local bat; bat="$(strategy_resolve "$CFG_STRATEGY")"
            strategy_parse "$bat"
            echo "стратегия: $bat"
            echo "WF_TCP=$WF_TCP"
            echo "WF_UDP=$WF_UDP"
            printf '%q ' "$(nfqws2_bin)" --qnum="$CFG_QNUM" --fwmark="$CFG_FWMARK" "${NFQWS_ARGS[@]}"
            echo
            ;;
        *) die "strategy list|current|set <имя>|show" ;;
    esac
}

cmd_interface() {
    if [ "${1:-}" = "" ]; then
        cfg_load
        echo "interface=$CFG_INTERFACE (сейчас: $(resolve_iface))"
        return 0
    fi
    # проверка root — до чтения/записи conf.env, аргумент сохраняется в подсказке
    need_root "interface $1"
    cfg_load
    cfg_set interface "$1" || die "не удалось сохранить interface=$1 в $CONF_FILE"
    log "interface=$1"
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        if systemctl restart "$UNIT_NAME"; then
            sleep 1
            cmd_status
        else
            die "не удалось перезапустить сервис $UNIT_NAME"
        fi
    fi
}

cmd_gamefilter() {
    local sub="${1:-status}"
    shift || true
    local mode="" tcp="" udp=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --mode) mode="${2:-}"; shift 2 ;;
            --tcp)  tcp="${2:-}"; shift 2 ;;
            --udp)  udp="${2:-}"; shift 2 ;;
            *) die "gamefilter: неизвестный параметр $1" ;;
        esac
    done
    local gf_file="$UTILS_DIR/game_filter.enabled"
    case "$sub" in
        status|show)
            gamefilter_status_text
            ;;
        disable)
            if [ ! -e "$gf_file" ]; then
                log "game filter уже выключен"
            else
                rm -f "$gf_file" || die "не удалось удалить $gf_file"
                log "game filter выключен"
            fi
            ;;
        enable)
            mode="${mode:-all}"
            tcp="${tcp:-1024-65535}"
            udp="${udp:-1024-65535}"
            validate_port_range "$tcp" || die "некорректный диапазон TCP: $tcp"
            validate_port_range "$udp" || die "некорректный диапазон UDP: $udp"
            case "$mode" in
                all|tcp|udp) ;;
                *) die "mode должен быть all|tcp|udp" ;;
            esac
            mkdir -p "$UTILS_DIR" || die "не удалось создать каталог $UTILS_DIR"
            local content
            case "$mode" in
                all) content="$(printf 'mode=all\ntcp=%s\nudp=%s' "$tcp" "$udp")" ;;
                tcp) content="$(printf 'mode=tcp\ntcp=%s' "$tcp")" ;;
                udp) content="$(printf 'mode=udp\nudp=%s' "$udp")" ;;
            esac
            if ! printf '%s\n' "$content" >"$gf_file"; then
                die "не удалось записать $gf_file"
            fi
            log "game filter включён (режим $mode)"
            ;;
        *) die "gamefilter status|enable [--mode all|tcp|udp] [--tcp R] [--udp R]|disable" ;;
    esac
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "gamefilter $sub"
        if systemctl restart "$UNIT_NAME"; then
            log "сервис перезапущен"
        else
            die "не удалось перезапустить сервис $UNIT_NAME"
        fi
    fi
}

cmd_youtube_ws() {
    local sub="${1:-status}"
    shift || true
    case "$sub" in
        status|show)
            youtube_ws_show
            ;;
        set)
            local m="${1:-}"
            case "$m" in
                disabled|ws-fake|ws-disorder|ws-disorder2) ;;
                *) die "режим: disabled|ws-fake|ws-disorder|ws-disorder2" ;;
            esac
            mkdir -p "$UTILS_DIR" || die "не удалось создать каталог $UTILS_DIR"
            printf 'mode=%s\n' "$m" >"$UTILS_DIR/youtube_ws.enabled" || die "не удалось записать $UTILS_DIR/youtube_ws.enabled"
            log "youtube-ws: mode=$m"
            if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
                need_root "youtube-ws set $m"
                if systemctl restart "$UNIT_NAME"; then
                    log "сервис перезапущен"
                else
                    die "не удалось перезапустить сервис $UNIT_NAME"
                fi
            fi
            ;;
        *) die "youtube-ws status|set <disabled|ws-fake|ws-disorder|ws-disorder2>" ;;
    esac
}

cmd_run() {
    need_root "$@"
    cfg_load
    ensure_user_lists
    local bat; bat="$(strategy_resolve "$CFG_STRATEGY")"
    strategy_parse "$bat"
    nft_apply
    local bin; bin="$(nfqws2_bin)"
    log "Запуск nfqws2 (${bat##*/})"
    cd "$ROOT_DIR" || die "cd $ROOT_DIR"
    local -a extra=()
    [ "${ZAPRET_DEBUG:-0}" = "1" ] && extra+=(--debug=1)
    exec "$bin" --qnum="$CFG_QNUM" --fwmark="$CFG_FWMARK" "${extra[@]}" "${NFQWS_ARGS[@]}"
}

cmd_ipset() {
    local sub="${1:-status}"
    shift || true
    cfg_load
    case "$sub" in
        status|show)
            echo "ipset: $(ipset_detect_mode) (строк: $(ipset_line_count))"
            echo "файл: $IPSET_FILE"
            ;;
        set)
            local want="${1:-}"
            [ -n "$want" ] || die "укажите режим IPSet: loaded|none|any"
            need_root "ipset set $want"
            ipset_set_mode "$want" || die "не удалось переключить режим IPSet"
            ipset_restart_if_active "ipset set $want" || die "режим IPSet изменён, но сервис не перезапустился"
            ;;
        update)
            need_root "ipset update"
            ipset_update || die "не удалось обновить ipset (текущий список не изменён)"
            ipset_restart_if_active "ipset update" || die "ipset обновлён, но сервис не перезапустился"
            ;;
        *) die "ipset status|set <loaded|none|any>|update" ;;
    esac
}

cmd_hosts() {
    local sub="${1:-status}"
    shift || true
    case "$sub" in
        status|show)
            if [ -f "$HOSTS_FILE" ]; then
                echo "hosts: $HOSTS_FILE (строк: $(grep -c '[^[:space:]]' "$HOSTS_FILE" 2>/dev/null || true))"
            else
                echo "hosts: файл $HOSTS_FILE отсутствует (выполните: service.sh hosts update)"
            fi
            ;;
        update)
            need_root "hosts update"
            hosts_update || die "не удалось обновить hosts"
            ;;
        *) die "hosts status|update" ;;
    esac
}

cmd_iface_check() {
    cfg_load
    [ "$CFG_INTERFACE" = "auto" ] || exit 0
    systemd_available || exit 0
    systemctl is-active --quiet "$UNIT_NAME" || exit 0
    local cur prev
    cur="$(resolve_iface)"
    prev="$(cat "$RUN_IFACE_FILE" 2>/dev/null || true)"
    if [ -n "$cur" ] && [ "$cur" != "$prev" ]; then
        logger -t zapret-dyl "интерфейс сменился: $prev -> $cur, перезапуск"
        systemctl restart "$UNIT_NAME"
    fi
}

# Пути, которыми управляет апстрим Flowseal/zapret2. Перед git pull локальные
# изменения в них сбрасываются: иначе изменённые .bat/lua/lists/bin-блобы
# делают дерево грязным и fast-forward (git pull --ff-only) падает.
UPDATE_MANAGED_PATHS=( '*.bat' 'lua' 'lists' 'bin/*.bin' )

git_reset_upstream_managed() {
    local -a dirty=()
    local line
    while IFS= read -r line; do
        [ -n "$line" ] && dirty+=("$line")
    done < <(git -C "$ROOT_DIR" status --porcelain --untracked-files=no -- "${UPDATE_MANAGED_PATHS[@]}" 2>/dev/null)
    [ "${#dirty[@]}" -gt 0 ] || return 0
    warn "локальные изменения в управляемых апстримом файлах будут сброшены перед git pull:"
    printf '  %s\n' "${dirty[@]}" >&2
    if ! git -C "$ROOT_DIR" checkout HEAD -- "${UPDATE_MANAGED_PATHS[@]}"; then
        warn "не удалось сбросить локальные изменения (git checkout HEAD -- *.bat lua lists bin/*.bin)"
        return 1
    fi
    log "управляемые апстримом файлы (*.bat, lua/, lists/, bin/*.bin) сброшены к HEAD"
    return 0
}

cmd_update() {
    if [ -d "$ROOT_DIR/.git" ]; then
        have git || die "не установлен git — обновление невозможно"
        git_reset_upstream_managed || die "не удалось подготовить дерево к обновлению (см. git status в $ROOT_DIR)"
        if ! git -C "$ROOT_DIR" pull --ff-only; then
            die "git pull --ff-only не удался: проверьте git status в $ROOT_DIR (локальные коммиты или изменения в прочих файлах)"
        fi
        log "репозиторий обновлён (git pull --ff-only)"
    else
        warn "это не git-репозиторий — обновление только вручную (свежий архив/файлы)"
    fi
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "update"
        systemctl restart "$UNIT_NAME" || die "не удалось перезапустить сервис $UNIT_NAME"
        log "сервис перезапущен"
    fi
}
