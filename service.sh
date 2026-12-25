#!/usr/bin/env bash
# =============================================================================
# zapret-discord-youtube-linux — Linux launcher for Flowseal strategies
# (nfqws2 из zapret2 + nftables + systemd)
# =============================================================================
# Лицензия: MIT. См. LICENSE и THIRD_PARTY.md.
# =============================================================================

set -o pipefail

_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/src/lib"
# shellcheck source=/dev/null
for _f in common.sh config.sh strategy.sh firewall.sh cli.sh tune.sh ipset.sh menu.sh; do
    # shellcheck disable=SC1090
    source "$_LIB_DIR/$_f"
done

usage() {
    cat <<'EOF'
zapret-discord-youtube-linux — запуск стратегий Flowseal/zapret2 на Linux

Использование: service.sh <команда> [аргументы]

  install [--no-start]            Установить systemd-сервис и запустить
  uninstall                       Остановить, удалить сервис и правила nftables
  start | stop | restart          Управление systemd-сервисом
  status                          Состояние сервиса и активные правила
  logs [-f]                       Журнал сервиса (journalctl)

  strategy list                   Список доступных стратегий (*.bat из Flowseal)
  strategy current                Текущая стратегия
  strategy set <имя>              Выбрать стратегию (можно без .bat, с автодополнением)
  strategy show                   Показать итоговую команду nfqws2 для текущей стратегии

  interface [auto|<iface>]        Интерфейс для перехвата (auto = по маршруту по умолчанию)
  gamefilter status|enable|disable [--mode all|tcp|udp] [--tcp RANGE] [--udp RANGE]
  youtube-ws status|set <mode>    Режим Youtube WS: disabled|ws-fake|ws-disorder|ws-disorder2
  ipset status                    Состояние IPSet-фильтра (lists/ipset-all.txt)
  ipset set <loaded|none|any>     Переключить режим IPSet (loaded — список, none — заглушка, any — пусто)
  ipset update                    Скачать свежий ipset из Flowseal (с бэкапом текущего)
  hosts status|update             Скачать hosts-список Flowseal в lists/hosts-flowseal.txt
  users-lists                     Создать/проверить пользовательские списки

  tune [--strategies "<имя>" ...] Автоподбор стратегии (YouTube + CDN/видео);
                                  имена с пробелами — в кавычках, можно через запятую
  update                          Обновить репозиторий (git pull) и перезапустить

  run                             Внутренняя команда для systemd (запуск nfqws2)
  firewall-down                   Внутренняя: снять таблицу nftables и вернуть conntrack
  iface-check                     Внутренняя: перезапуск при смене интерфейса

Без аргументов (двойной клик по zapret-service.desktop или ./service.sh в терминале)
открывается интерактивное меню в стиле service.bat из Flowseal.
EOF
}

main() {
    local cmd="${1:-}"
    shift || true

    case "$cmd" in
        install)       cmd_install "$@" ;;
        uninstall)     cmd_uninstall "$@" ;;
        start)         cmd_service start ;;
        stop)          cmd_service stop ;;
        restart)       cmd_service restart ;;
        status)        cmd_status ;;
        logs)          cmd_logs "$@" ;;
        strategy)      cmd_strategy "$@" ;;
        interface|iface) cmd_interface "$@" ;;
        gamefilter)    cmd_gamefilter "$@" ;;
        youtube-ws)    cmd_youtube_ws "$@" ;;
        ipset)         cmd_ipset "$@" ;;
        hosts)         cmd_hosts "$@" ;;
        users-lists)   ensure_user_lists && log "Пользовательские списки в порядке ($ROOT_DIR/lists)" ;;
        tune)          cmd_tune "$@" ;;
        update)        cmd_update ;;
        run)           cmd_run ;;
        firewall-down) nft_down ;;
        iface-check)   cmd_iface_check ;;
        __menu)        menu_loop ;;
        -h|--help|help) usage ;;
        "")            cmd_menu_entry ;;
        *) die "Неизвестная команда: $cmd (см. service.sh --help)" ;;
    esac
}

main "$@"
