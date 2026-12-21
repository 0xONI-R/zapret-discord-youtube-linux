#!/usr/bin/env bash
# Команды CLI

# ---------------------------------------------------------------------------
systemd_available() { have systemctl && [ -d /run/systemd/system ]; }

cmd_install() {
    need_root "$@"
    have nft || die "не установлен nftables (apt install nftables)"
    systemd_available || die "systemd не активен"
    have ip || die "нет iproute2"

    [ -f "$CONF_FILE" ] || cfg_defaults_file
    cfg_load
    ensure_user_lists

    local bin; bin="$(nfqws2_bin)"
    [ -x "$bin" ] || die "нет бинарника nfqws2: $bin"
    [ -x "$ROOT_DIR/service.sh" ] || chmod +x "$ROOT_DIR/service.sh"

    sed "s#@ROOT@#$ROOT_DIR#g" "$ROOT_DIR/packaging/zapret-discord-youtube-linux.service" >"$UNIT_FILE"
    chmod 644 "$UNIT_FILE"
    systemctl daemon-reload
    systemctl enable "$UNIT_NAME" >/dev/null 2>&1 || true

    # интерфейс-автопереключатель (NetworkManager)
    if [ -d /etc/NetworkManager/dispatcher.d ]; then
        sed -e "s#@ROOT@#$ROOT_DIR#g" "$ROOT_DIR/packaging/90-zapret-dyl-iface" >/etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface
        chmod 755 /etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface
    fi

    log "Установлено: $UNIT_FILE"
    if [ "${1:-}" != "--no-start" ]; then
        systemctl restart "$UNIT_NAME"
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
    systemd_available && systemctl daemon-reload
    nft_down
    log "Сервис, правила nftables и NetworkManager-хук удалены"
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
            [ -n "$name" ] || die "укажите имя стратегии"
            local bat; bat="$(strategy_resolve "$name")"
            local base; base="$(basename "$bat")"
            cfg_set strategy "$base"
            log "Стратегия: $base"
            if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
                need_root "$@"
                systemctl restart "$UNIT_NAME"
                sleep 1
                cmd_status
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
    cfg_load
    if [ "${1:-}" = "" ]; then
        echo "interface=$CFG_INTERFACE (сейчас: $(resolve_iface))"
        return 0
    fi
    cfg_set interface "$1"
    log "interface=$1"
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "$@"
        systemctl restart "$UNIT_NAME"
        sleep 1
        cmd_status
    fi
}

cmd_gamefilter() {
    local sub="${1:-status}"
    shift || true
    local mode="" tcp="" udp=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --mode) mode="$2"; shift 2 ;;
            --tcp)  tcp="$2"; shift 2 ;;
            --udp)  udp="$2"; shift 2 ;;
            *) die "gamefilter: неизвестный параметр $1" ;;
        esac
    done
    case "$sub" in
        status|show)
            gamefilter_status_text
            ;;
        disable)
            rm -f "$UTILS_DIR/game_filter.enabled"
            log "game filter выключен"
            ;;
        enable)
            mode="${mode:-all}"
            tcp="${tcp:-1024-65535}"
            udp="${udp:-1024-65535}"
            validate_port_range "$tcp" || die "некорректный диапазон TCP: $tcp"
            validate_port_range "$udp" || die "некорректный диапазон UDP: $udp"
            case "$mode" in
                all) printf 'mode=all\ntcp=%s\nudp=%s\n' "$tcp" "$udp" >"$UTILS_DIR/game_filter.enabled" ;;
                tcp) printf 'mode=tcp\ntcp=%s\n' "$tcp" >"$UTILS_DIR/game_filter.enabled" ;;
                udp) printf 'mode=udp\nudp=%s\n' "$udp" >"$UTILS_DIR/game_filter.enabled" ;;
                *) die "mode должен быть all|tcp|udp" ;;
            esac
            log "game filter включён (режим $mode)"
            ;;
        *) die "gamefilter status|enable [--mode all|tcp|udp] [--tcp R] [--udp R]|disable" ;;
    esac
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "$@"
        systemctl restart "$UNIT_NAME"
        log "сервис перезапущен"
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
            mkdir -p "$UTILS_DIR"
            echo "mode=$m" >"$UTILS_DIR/youtube_ws.enabled"
            log "youtube-ws: mode=$m"
            if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
                need_root "$@"
                systemctl restart "$UNIT_NAME"
                log "сервис перезапущен"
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

cmd_update() {
    if [ -d "$ROOT_DIR/.git" ]; then
        git -C "$ROOT_DIR" pull --ff-only || die "git pull не удался"
    else
        warn "это не git-репозиторий — обновление только вручную"
    fi
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "$@"
        systemctl restart "$UNIT_NAME" && log "сервис перезапущен"
    fi
}
