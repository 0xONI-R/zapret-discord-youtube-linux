#!/usr/bin/env bash
# Интерактивное меню в стиле service.bat (Flowseal/zapret-discord-youtube)

MENU_VERSION="2.0.0"

_menu_have_tty() { [ -t 0 ] && [ -t 1 ]; }

_menu_clear() {
    if _menu_have_tty; then
        # очищает и экран, и scrollback (CSI 2J + CSI 3J), не зависит от terminfo
        printf '\033[H\033[2J\033[3J'
    fi
}

_menu_svc_installed() { [ -f "$UNIT_FILE" ]; }

_menu_svc_active() { systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; }

_menu_ytws_mode() {
    local f="$UTILS_DIR/youtube_ws.enabled" m=""
    [ -f "$f" ] && m="$(grep -i -E '^mode=[a-z0-9-]+$' "$f" | tail -1 | cut -d= -f2)"
    echo "${m:-ws-disorder}"
}

_menu_gf_text() {
    local f="$UTILS_DIR/game_filter.enabled"
    if [ -f "$f" ]; then
        local mode
        mode="$(grep -i '^mode=' "$f" | tail -1 | cut -d= -f2)"
        echo "ВКЛ (${mode:-all})"
    else
        echo "выкл"
    fi
}

_menu_pause() {
    if _menu_have_tty; then
        echo
        read -r -p "   Нажмите Enter для возврата в меню..." _ || true
    fi
}

# ---------------------------------------------------------------------------
# Пункты меню
# ---------------------------------------------------------------------------
_menu_choose_strategy() {
    cfg_load
    local -a list=()
    local b
    while IFS= read -r b; do list+=("$b"); done < <(strategy_list_files)

    echo
    echo "  Доступные стратегии:"
    local i
    for i in "${!list[@]}"; do
        if [ "${list[$i]}" = "$CFG_STRATEGY" ]; then
            printf '   %2d. %s   <- текущая\n' "$((i + 1))" "${list[$i]}"
        else
            printf '   %2d. %s\n' "$((i + 1))" "${list[$i]}"
        fi
    done
    echo "    0. Назад"

    local n
    IFS= read -r -p "   Номер стратегии: " n || return 0
    if [ -z "$n" ] || [ "$n" = "0" ]; then return 0; fi
    if ! [[ "$n" =~ ^[0-9]+$ ]]; then echo "   Некорректный ввод"; return 0; fi
    local idx=$((n - 1))
    if [ "$idx" -lt 0 ] || [ "$idx" -ge "${#list[@]}" ]; then
        echo "   Нет такого пункта"
        return 0
    fi
    local bat="${list[$idx]}"
    if ! cfg_set strategy "$bat"; then
        echo "   Ошибка: не удалось сохранить стратегию в $CONF_FILE"
        return 1
    fi
    log "Стратегия: $bat"
    if _menu_svc_active; then
        systemctl restart "$UNIT_NAME"
        sleep 1
        cmd_status
    fi
}

_menu_gamefilter() {
    echo
    gamefilter_status_text
    echo
    echo "     1. Включить (TCP+UDP, 1024-65535)"
    echo "     2. Включить только TCP"
    echo "     3. Включить только UDP"
    echo "     4. Включить со своими диапазонами"
    echo "     5. Выключить"
    echo "     6. Показать статус"
    echo "     0. Назад"
    local g
    IFS= read -r -p "   Выберите: " g || return 0
    case "$g" in
        1) cmd_gamefilter enable --mode all ;;
        2) cmd_gamefilter enable --mode tcp ;;
        3) cmd_gamefilter enable --mode udp ;;
        4)
            local tcp udp
            IFS= read -r -p "   TCP-диапазон [1024-65535]: " tcp || return 0
            IFS= read -r -p "   UDP-диапазон [1024-65535]: " udp || return 0
            tcp="${tcp:-1024-65535}"
            udp="${udp:-1024-65535}"
            cmd_gamefilter enable --mode all --tcp "$tcp" --udp "$udp"
            ;;
        5) cmd_gamefilter disable ;;
        6) cmd_gamefilter status ;;
        *) return 0 ;;
    esac
}

_menu_youtube_ws() {
    echo
    echo "   Текущий режим: $(_menu_ytws_mode)"
    echo
    echo "     1. disabled      — выключить Youtube WS"
    echo "     2. ws-fake       — fake TLS + disorder"
    echo "     3. ws-disorder   — multidisorder (по умолчанию Flowseal)"
    echo "     4. ws-disorder2  — расширенный multidisorder"
    echo "     0. Назад"
    local m
    IFS= read -r -p "   Выберите: " m || return 0
    case "$m" in
        1) cmd_youtube_ws set disabled ;;
        2) cmd_youtube_ws set ws-fake ;;
        3) cmd_youtube_ws set ws-disorder ;;
        4) cmd_youtube_ws set ws-disorder2 ;;
        *) return 0 ;;
    esac
}

_menu_ipset() {
    local cur
    cur="$(ipset_detect_mode)"
    echo
    echo "   Текущий режим IPSet: $cur (строк: $(ipset_line_count))"
    echo
    echo "     1. loaded — реальный список (lists/ipset-all.txt)"
    echo "     2. none   — заглушка 203.0.113.113/32"
    echo "     3. any    — пустой файл (IPSet-фильтр не используется)"
    echo "     4. Обновить список из Flowseal"
    echo "     0. Назад"
    local m
    IFS= read -r -p "   Выберите: " m || return 0
    case "$m" in
        1) cmd_ipset set loaded ;;
        2) cmd_ipset set none ;;
        3) cmd_ipset set any ;;
        4) cmd_ipset update ;;
        *) return 0 ;;
    esac
}

_menu_interface() {
    cfg_load
    local cur; cur="$(resolve_iface 2>/dev/null || echo '?')"
    echo
    echo "   Сейчас: interface=$CFG_INTERFACE (фактически: $cur)"
    echo
    echo "  Доступные интерфейсы:"
    echo "     0. auto (по маршруту по умолчанию)"
    local -a ifs=()
    local line name i=0
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        ifs+=("$name")
        i=$((i + 1))
        printf '   %2d. %s\n' "$i" "$name"
    done < <(ip -o link show 2>/dev/null | sed -E 's/^[0-9]+: ([^:@]+).*/\1/' | grep -v '^lo$')

    local n
    IFS= read -r -p "   Выберите: " n || return 0
    if [ -z "$n" ] || [ "$n" = "0" ]; then
        cmd_interface auto
        return 0
    fi
    if ! [[ "$n" =~ ^[0-9]+$ ]]; then echo "   Некорректный ввод"; return 0; fi
    local idx=$((n - 1))
    if [ "$idx" -lt 0 ] || [ "$idx" -ge "${#ifs[@]}" ]; then echo "   Нет такого пункта"; return 0; fi
    cmd_interface "${ifs[$idx]}"
}

_menu_diagnostics() {
    local blocker
    echo
    echo "  == Система =="
    echo "   хост: $(hostname)   ядро: $(uname -r)   арх: $(uname -m)"
    blocker="$(ancestor_other_traverse_blocker "$ROOT_DIR")"
    if [ -n "$blocker" ]; then
        echo "   доступ к каталогу: БЛОКЕР $blocker (нет o+x — nfqws2 не прочитает lists/lua/bin)"
    else
        echo "   доступ к каталогу: OK (путь $ROOT_DIR проходим для всех)"
    fi
    if have nft; then
        echo "   nftables: $(nft --version 2>/dev/null | head -1)"
    else
        echo "   nftables: НЕ УСТАНОВЛЕН (apt install nftables)"
    fi
    if systemd_available; then echo "   systemd: активен"; else echo "   systemd: НЕ активен"; fi
    if have ip; then echo "   iproute2: $(ip -V 2>/dev/null)"; else echo "   iproute2: НЕ УСТАНОВЛЕН"; fi
    local bin
    bin="$(nfqws2_bin 2>/dev/null || true)"
    if [ -n "$bin" ] && [ -x "$bin" ]; then
        echo "   nfqws2: $("$bin" --version 2>/dev/null | head -1)"
    else
        echo "   nfqws2: бинарник не найден или не исполняем ($bin)"
    fi
    echo
    echo "  == Сеть =="
    echo "   интерфейс: $(resolve_iface 2>/dev/null || echo '?')"
    ip route show default 2>/dev/null | sed 's/^/   /'
    echo
    echo "  == Сервис =="
    if [ -f "$UNIT_FILE" ]; then echo "   unit: $UNIT_FILE (есть)"; else echo "   unit: $UNIT_FILE (нет — сервис не установлен)"; fi
    systemd_available && systemctl is-active "$UNIT_NAME" 2>/dev/null | sed 's/^/   active: /'
    if pgrep -x nfqws2 >/dev/null 2>&1; then
        pgrep -af nfqws2 | sed 's/^/   /'
    else
        echo "   nfqws2 не запущен"
    fi
    echo
    echo "  == nftables =="
    if nft list table inet zapretdyl >/dev/null 2>&1; then
        echo "   таблица inet zapretdyl активна"
    else
        echo "   таблица inet zapretdyl отсутствует"
    fi
    echo
    echo "  == IPSet =="
    echo "   режим: $(ipset_detect_mode)   строк: $(ipset_line_count)"
    if [ -f "${IPSET_FILE}.backup" ]; then
        echo "   бэкап: ${IPSET_FILE}.backup (строк: $(grep -c '[^[:space:]]' "${IPSET_FILE}.backup" 2>/dev/null || true))"
    else
        echo "   бэкап: ${IPSET_FILE}.backup отсутствует"
    fi
    echo
    echo "  == yt-dlp (нужен только для tune) =="
    if have yt-dlp; then yt-dlp --version; else echo "   yt-dlp не установлен"; fi
}

# ---------------------------------------------------------------------------
# Основной цикл меню
# ---------------------------------------------------------------------------
cmd_menu_entry() {
    if _menu_have_tty; then
        if [ "$(id -u)" -ne 0 ]; then
            if have sudo; then
                exec sudo -- bash "$ROOT_DIR/service.sh" __menu
            elif have pkexec; then
                exec pkexec -- bash "$ROOT_DIR/service.sh" __menu
            fi
            warn "нужен root: sudo bash $ROOT_DIR/service.sh"
            return 0
        fi
        menu_loop
    else
        usage
    fi
}

menu_loop() {
    cfg_load
    local c=""
    while true; do
        cfg_load
        _menu_clear
        local strat iface iface_txt
        strat="$CFG_STRATEGY"
        iface="$(resolve_iface 2>/dev/null || echo '?')"
        if [ "$CFG_INTERFACE" = "auto" ]; then
            iface_txt="auto ($iface)"
        else
            iface_txt="$CFG_INTERFACE"
        fi

        echo
        echo "  ZAPRET SERVICE MANAGER v$MENU_VERSION (nfqws2)"
        echo "  Стратегия: $strat"
        echo "  ----------------------------------------"
        echo
        echo "  :: СЕРВИС"
        if _menu_svc_installed; then
            echo "     1. Переустановить сервис"
        else
            echo "     1. Установить сервис"
        fi
        echo "     2. Удалить сервис"
        echo "     3. Проверить статус"
        echo
        echo "  :: НАСТРОЙКИ"
        printf '     4. Стратегия            [%s]\n' "$strat"
        printf '     5. Game Filter          [%s]\n' "$(_menu_gf_text)"
        printf '     6. YouTube WS           [%s]\n' "$(_menu_ytws_mode)"
        printf '     7. Интерфейс            [%s]\n' "$iface_txt"
        printf '     8. IPSet Filter         [%s]\n' "$(ipset_detect_mode)"
        echo
        echo "  :: ОБСЛУЖИВАНИЕ"
        echo "     9. Обновить (git pull)"
        echo "    10. Автоподбор стратегии (tune)"
        echo "    11. Журнал сервиса"
        echo "    12. Диагностика"
        echo "    13. Обновить IPSet (Flowseal)"
        echo "    14. Обновить Hosts (Flowseal)"
        echo
        echo "  ----------------------------------------"
        echo "     0. Выход"
        echo

        c=""
        IFS= read -r -p "   Выберите пункт (0-14): " c || { echo; break; }

        # перед выводом результата действия стираем меню, чтобы не копилась «простыня»
        if [ "$c" != "0" ]; then
            _menu_clear
        fi

        case "$c" in
            1) cmd_install ;;
            2)
                local ans
                IFS= read -r -p "   Удалить сервис zapret? (y/N): " ans || ans=""
                case "${ans,,}" in y|yes|д|да) cmd_uninstall ;; *) echo "   Отменено" ;; esac
                ;;
            3) cmd_status ;;
            4) _menu_choose_strategy ;;
            5) _menu_gamefilter ;;
            6) _menu_youtube_ws ;;
            7) _menu_interface ;;
            8) _menu_ipset ;;
            9) cmd_update ;;
            10)
                local ans
                IFS= read -r -p "   Перебрать все стратегии? Может занять несколько минут (y/N): " ans || ans=""
                case "${ans,,}" in y|yes|д|да) cmd_tune ;; *) echo "   Отменено" ;; esac
                ;;
            11) cmd_logs ;;
            12) _menu_diagnostics ;;
            13) cmd_ipset update ;;
            14) cmd_hosts update ;;
            0) break ;;
            "") ;;
            *) echo "   Некорректный пункт: $c" ;;
        esac

        if [ "$c" != "0" ]; then
            _menu_pause
        fi
    done
}
