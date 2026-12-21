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

cmd_tune() {
    need_root "$@"
    cfg_load
    systemd_available || die "tune требует systemd"

    local only=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --strategies) only="$2"; shift 2 ;;
            *) die "tune: неизвестный параметр $1" ;;
        esac
    done

    local -a candidates=()
    if [ -n "$only" ]; then
        read -r -a candidates <<<"$only"
    else
        while IFS= read -r b; do candidates+=("$b"); done < <(strategy_list_files)
    fi

    local old_strategy="$CFG_STRATEGY"

    echo "Беру тестовую ссылку на видеопоток (yt-dlp)..."
    local vurl; vurl="$(_tune_get_video_url)"
    if [ -z "$vurl" ]; then
        echo "yt-dlp недоступен или не смог получить ссылку — проверяю только страницу/CDN"
    else
        echo "Поток: $(printf '%s' "$vurl" | cut -c1-80)..."
    fi
    echo

    local best="" best_score=0 best_file=""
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
    if [ -n "$best_file" ]; then
        cfg_set strategy "$best_file"
        systemctl restart "$UNIT_NAME"
        echo "Лучшая: $best_file (score=$best_score) — применена"
    else
        cfg_set strategy "$old_strategy"
        systemctl restart "$UNIT_NAME"
        warn "ни одна стратегия не дала результата; возвращена прежняя: $old_strategy"
    fi
}
