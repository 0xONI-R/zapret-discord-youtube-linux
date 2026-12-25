#!/usr/bin/env bash
# Автоподбор стратегии: проверяет страницу YouTube и (при наличии yt-dlp) реальный видеопоток

_tune_get_video_url() {
    local video_id="${1:-jNQXAC9IVRw}"
    have yt-dlp || return 0
    timeout 45 yt-dlp --no-update -4 -q -f 18 -g "https://www.youtube.com/watch?v=$video_id" 2>/dev/null | head -1
}

_tune_test_one() {
    local bat="$1" vurl="$2"
    local base; base="$(basename "$bat")"
    cfg_set strategy "$base"
    systemctl restart "$UNIT_NAME" >/dev/null 2>&1
    sleep 2
    local yt cdn vid
    yt="$(curl -s -m 8 -o /dev/null -w '%{http_code}' https://www.youtube.com/ 2>/dev/null)"
    cdn="$(curl -s -m 8 -o /dev/null -w '%{http_code}' https://redirector.googlevideo.com/ 2>/dev/null)"
    vid="-"
    if [ -n "$vurl" ]; then
        vid="$(curl -s -m 12 -r 0-200000 -o /dev/null -w '%{http_code}/%{size_download}b' "$vurl" 2>/dev/null)"
    fi
    printf '%-42s | yt=%s | cdn=%s | video=%s\n' "$base" "$yt" "$cdn" "$vid"
    TUNE_LAST_SCORE=0
    case "$vid" in 200/*|206/*) TUNE_LAST_SCORE=3 ;; esac
    if [ "$TUNE_LAST_SCORE" -eq 0 ] && [ "$yt" = "200" ]; then TUNE_LAST_SCORE=1; fi
}

# Возвращает прежнюю стратегию в conf.env и перезапускает сервис.
# Используется и при штатном «ничего не подошло», и из trap при Ctrl-C/TERM.
_tune_restore_old() {
    [ -n "${TUNE_OLD_STRATEGY:-}" ] || return 0
    if cfg_set strategy "$TUNE_OLD_STRATEGY"; then
        systemctl restart "$UNIT_NAME" >/dev/null 2>&1 || warn "не удалось перезапустить $UNIT_NAME"
    else
        warn "не удалось вернуть прежнюю стратегию $TUNE_OLD_STRATEGY в $CONF_FILE"
    fi
    TUNE_OLD_STRATEGY=""
}

_tune_on_signal() {
    local code="$1"
    if [ -n "${TUNE_OLD_STRATEGY:-}" ]; then
        warn "tune прерван — возвращаю прежнюю стратегию: $TUNE_OLD_STRATEGY"
        _tune_restore_old
    fi
    exit "$code"
}

cmd_tune() {
    need_root "$@"
    cfg_load
    systemd_available || die "tune требует systemd"

    # --strategies принимает одно или несколько имён (каждое — отдельным
    # аргументом; имена стратегий содержат пробелы, поэтому нужны кавычки).
    # Внутри одного аргумента дополнительно поддерживается список через запятую.
    local -a want=()
    local item
    while [ $# -gt 0 ]; do
        case "$1" in
            --strategies)
                shift
                [ $# -gt 0 ] || die "tune: --strategies требует имя стратегии (имена с пробелами берите в кавычки)"
                while [ $# -gt 0 ]; do
                    case "$1" in
                        --*) break ;;
                    esac
                    local -a parts=()
                    IFS=',' read -r -a parts <<<"$1"
                    for item in "${parts[@]}"; do
                        item="${item#"${item%%[![:space:]]*}"}"
                        item="${item%"${item##*[![:space:]]}"}"
                        [ -n "$item" ] && want+=("$item")
                    done
                    shift
                done
                ;;
            *) die "tune: неизвестный параметр $1 (см. service.sh --help)" ;;
        esac
    done

    local -a candidates=()
    if [ "${#want[@]}" -gt 0 ]; then
        local w resolved base seen_bat
        for w in "${want[@]}"; do
            resolved="$(strategy_resolve "$w")" || exit 1
            base="$(basename "$resolved")"
            for seen_bat in "${candidates[@]}"; do
                [ "$seen_bat" = "$base" ] && continue 2
            done
            candidates+=("$base")
        done
    else
        while IFS= read -r b; do candidates+=("$b"); done < <(strategy_list_files)
    fi
    [ "${#candidates[@]}" -gt 0 ] || die "tune: нет стратегий для проверки"

    local old_strategy="$CFG_STRATEGY"
    TUNE_OLD_STRATEGY="$old_strategy"
    trap '_tune_on_signal 130' INT
    trap '_tune_on_signal 143' TERM

    echo "Беру тестовую ссылку на видеопоток (yt-dlp)..."
    local vurl; vurl="$(_tune_get_video_url)"
    if [ -z "$vurl" ]; then
        echo "yt-dlp недоступен или не смог получить ссылку — проверяю только страницу/CDN"
    else
        echo "Поток: $(printf '%s' "$vurl" | cut -c1-80)..."
    fi
    echo

    local best_score=0 best_file=""
    local bat
    for bat in "${candidates[@]}"; do
        [ -f "$ROOT_DIR/$bat" ] || continue
        printf '  тест %-40s ... ' "$bat"
        _tune_test_one "$ROOT_DIR/$bat" "$vurl"
        if [ "$TUNE_LAST_SCORE" -gt "$best_score" ]; then
            best_score="$TUNE_LAST_SCORE"; best_file="$bat"
        fi
    done

    echo
    trap - INT TERM
    if [ -n "$best_file" ]; then
        if cfg_set strategy "$best_file" && systemctl restart "$UNIT_NAME"; then
            TUNE_OLD_STRATEGY=""
            echo "Лучшая: $best_file (score=$best_score) — применена"
        else
            _tune_restore_old
            die "не удалось применить $best_file — возвращена прежняя стратегия: $old_strategy"
        fi
    else
        _tune_restore_old
        warn "ни одна стратегия не дала результата; возвращена прежняя: $old_strategy"
    fi
}
