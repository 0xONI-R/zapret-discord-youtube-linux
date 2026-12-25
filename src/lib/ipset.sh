#!/usr/bin/env bash
# IPSet-фильтр (lists/ipset-all.txt) и hosts-список Flowseal
# Аналог :ipset_switch_status / :ipset_switch / :ipset_update / :hosts_update из service.bat

IPSET_FILE="$LISTS_DIR/ipset-all.txt"
IPSET_BACKUP="$IPSET_FILE.backup"
IPSET_PLACEHOLDER="203.0.113.113/32"
IPSET_URL="${ZAPRET_IPSET_URL:-https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt}"
HOSTS_FILE="$LISTS_DIR/hosts-flowseal.txt"
HOSTS_URL="${ZAPRET_HOSTS_URL:-https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/hosts}"

# loaded — реальный список, none — заглушка 203.0.113.113/32, any — пустой файл
ipset_detect_mode() {
    local f="$IPSET_FILE"
    if [ ! -f "$f" ] || ! grep -q '[^[:space:]]' "$f" 2>/dev/null; then
        echo any
    elif grep -qF "$IPSET_PLACEHOLDER" "$f" 2>/dev/null; then
        echo none
    else
        echo loaded
    fi
}

ipset_line_count() {
    local n
    n="$(grep -c '[^[:space:]]' "$IPSET_FILE" 2>/dev/null || true)"
    echo "${n:-0}"
}

_download_to() {
    local url="$1" out="$2"
    if have curl; then
        curl -fsSL --connect-timeout 15 --max-time 120 --retry 2 -o "$out" "$url"
    elif have wget; then
        wget -q -T 30 -t 2 -O "$out" "$url"
    else
        warn "нужен curl или wget для скачивания $url"
        return 1
    fi
}

ipset_restart_if_active() {
    local cmd="$1"
    if systemd_available && systemctl is-active --quiet "$UNIT_NAME" 2>/dev/null; then
        need_root "$cmd"
        if systemctl restart "$UNIT_NAME"; then
            log "сервис перезапущен"
        else
            warn "не удалось перезапустить сервис $UNIT_NAME"
            return 1
        fi
    else
        log "сервис не запущен — изменения применятся при следующем запуске"
    fi
    return 0
}

# ipset_set_mode loaded|none|any — переключает режим (логика service.bat: ipset_switch)
ipset_set_mode() {
    local want="$1" cur
    case "$want" in
        loaded|none|any) ;;
        *) warn "неизвестный режим IPSet: '$want' (допустимо: loaded|none|any)"; return 1 ;;
    esac
    if [ ! -f "$CONF_FILE" ]; then
        cfg_defaults_file || return 1
    fi
    [ -w "$CONF_FILE" ] || { warn "нет прав на запись $CONF_FILE (запустите через sudo)"; return 1; }
    mkdir -p "$LISTS_DIR" || { warn "не удалось создать каталог $LISTS_DIR"; return 1; }

    cur="$(ipset_detect_mode)"
    if [ "$want" = "$cur" ]; then
        cfg_set ipset_mode "$want" || { warn "не удалось сохранить ipset_mode в $CONF_FILE"; return 1; }
        log "IPSet: режим уже $want (строк: $(ipset_line_count))"
        return 0
    fi

    case "$want" in
        none)
            # loaded -> none: текущий список сохраняем в .backup
            if [ "$cur" = loaded ]; then
                if ! cp -f "$IPSET_FILE" "$IPSET_BACKUP"; then
                    warn "не удалось сохранить резервную копию $IPSET_BACKUP"
                    return 1
                fi
            fi
            if ! printf '%s\n' "$IPSET_PLACEHOLDER" >"$IPSET_FILE"; then
                warn "не удалось записать $IPSET_FILE"
                return 1
            fi
            ;;
        any)
            if ! : >"$IPSET_FILE"; then
                warn "не удалось очистить $IPSET_FILE"
                return 1
            fi
            ;;
        loaded)
            if [ ! -s "$IPSET_BACKUP" ]; then
                warn "нет резервной копии $IPSET_BACKUP — выполните: service.sh ipset update"
                return 1
            fi
            if ! grep -q '[^[:space:]]' "$IPSET_BACKUP" 2>/dev/null || grep -qF "$IPSET_PLACEHOLDER" "$IPSET_BACKUP" 2>/dev/null; then
                warn "резервная копия $IPSET_BACKUP не содержит списка IPSet"
                return 1
            fi
            if ! cp -f "$IPSET_BACKUP" "$IPSET_FILE"; then
                warn "не удалось восстановить $IPSET_FILE из $IPSET_BACKUP"
                return 1
            fi
            ;;
    esac

    if ! cfg_set ipset_mode "$want"; then
        warn "режим IPSet применён к $IPSET_FILE, но не сохранён в $CONF_FILE"
        return 1
    fi
    log "IPSet: режим $want (строк: $(ipset_line_count))"
    return 0
}

# ipset_update — скачивает свежий ipset-service.txt из Flowseal с проверкой и бэкапом
ipset_update() {
    local tmp lf lines valid cur
    if ! have curl && ! have wget; then
        warn "нужен curl или wget для обновления ipset"
        return 1
    fi
    mkdir -p "$LISTS_DIR" || { warn "не удалось создать каталог $LISTS_DIR"; return 1; }
    tmp="$(mktemp 2>/dev/null)" || { warn "не удалось создать временный файл"; return 1; }
    lf="${tmp}.lf"
    log "Обновление ipset из Flowseal: $IPSET_URL"
    if ! _download_to "$IPSET_URL" "$tmp"; then
        rm -f "$tmp" "$lf"
        warn "не удалось скачать список ipset (сеть или HTTP-ошибка): $IPSET_URL"
        warn "текущий $IPSET_FILE не изменён"
        return 1
    fi
    if ! tr -d '\r' <"$tmp" >"$lf"; then
        rm -f "$tmp" "$lf"
        warn "не удалось обработать скачанный файл"
        return 1
    fi
    rm -f "$tmp"
    lines="$(grep -c '[^[:space:]]' "$lf" 2>/dev/null || true)"
    valid="$(grep -cE '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$|^[0-9a-fA-F:]+/[0-9]{1,3}$' "$lf" 2>/dev/null || true)"
    lines="${lines:-0}"
    valid="${valid:-0}"
    if [ "$valid" -lt 100 ]; then
        rm -f "$lf"
        warn "скачанный файл не похож на список ipset (строк: $lines, корректных CIDR: $valid)"
        warn "текущий $IPSET_FILE не изменён"
        return 1
    fi
    cur="$(ipset_detect_mode)"
    if [ "$cur" = loaded ]; then
        if ! cp -f "$IPSET_FILE" "$IPSET_BACKUP"; then
            rm -f "$lf"
            warn "не удалось сохранить резервную копию $IPSET_BACKUP"
            return 1
        fi
    else
        warn "режим IPSet был '$cur' — после обновления он станет 'loaded'"
    fi
    if ! mv -f "$lf" "$IPSET_FILE"; then
        rm -f "$lf"
        warn "не удалось записать $IPSET_FILE"
        return 1
    fi
    chmod 644 "$IPSET_FILE" 2>/dev/null || true
    cfg_set ipset_mode loaded || warn "не удалось сохранить ipset_mode=loaded в $CONF_FILE"
    log "IPSet обновлён: $IPSET_FILE (корректных записей: $valid из $lines строк)"
    return 0
}

# hosts_update — скачивает .service/hosts Flowseal в lists/hosts-flowseal.txt.
# /etc/hosts не изменяется: только проверка и подсказка.
hosts_update() {
    local tmp lf n first last
    if ! have curl && ! have wget; then
        warn "нужен curl или wget для обновления hosts"
        return 1
    fi
    mkdir -p "$LISTS_DIR" || { warn "не удалось создать каталог $LISTS_DIR"; return 1; }
    tmp="$(mktemp 2>/dev/null)" || { warn "не удалось создать временный файл"; return 1; }
    lf="${tmp}.lf"
    log "Обновление hosts из Flowseal: $HOSTS_URL"
    if ! _download_to "$HOSTS_URL" "$tmp"; then
        rm -f "$tmp" "$lf"
        warn "не удалось скачать hosts-список (сеть или HTTP-ошибка): $HOSTS_URL"
        return 1
    fi
    if ! tr -d '\r' <"$tmp" >"$lf"; then
        rm -f "$tmp" "$lf"
        warn "не удалось обработать скачанный файл"
        return 1
    fi
    rm -f "$tmp"
    n="$(grep -cE '^[0-9a-fA-F:.]+[[:space:]]+[^#[:space:]]' "$lf" 2>/dev/null || true)"
    n="${n:-0}"
    if [ "$n" -lt 10 ]; then
        rm -f "$lf"
        warn "скачанный файл не похож на hosts-список Flowseal (записей: $n)"
        return 1
    fi
    if [ -f "$HOSTS_FILE" ]; then
        if ! cp -f "$HOSTS_FILE" "$HOSTS_FILE.backup"; then
            rm -f "$lf"
            warn "не удалось сохранить резервную копию $HOSTS_FILE.backup"
            return 1
        fi
    fi
    if ! mv -f "$lf" "$HOSTS_FILE"; then
        rm -f "$lf"
        warn "не удалось записать $HOSTS_FILE"
        return 1
    fi
    chmod 644 "$HOSTS_FILE" 2>/dev/null || true
    log "Hosts: сохранён $HOSTS_FILE (записей: $n)"

    first="$(head -n 1 "$HOSTS_FILE")"
    last="$(tail -n 1 "$HOSTS_FILE")"
    if [ -f /etc/hosts ] && grep -qF -- "$first" /etc/hosts && grep -qF -- "$last" /etc/hosts; then
        log "Hosts: /etc/hosts уже содержит актуальные записи Flowseal"
    else
        warn "Hosts: /etc/hosts не содержит актуальные записи Flowseal (первая/последняя строка не найдены)"
        warn "Файл /etc/hosts не изменялся; при необходимости добавьте записи из $HOSTS_FILE вручную"
    fi
    return 0
}
