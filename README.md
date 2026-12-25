# zapret-discord-youtube-linux

Linux-порт стратегий **[Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)** (оригинал — под Windows/WinDivert) на движок **nfqws2** из [bol-van/zapret2](https://github.com/bol-van/zapret2) + **nftables** + **systemd**.

Стратегии Flowseal (`general (*).bat`) используются **как есть** — без переписывания: лаунчер сам разбирает `.bat`, подставляет пути/переменные (`%BIN%`, `%LISTS%`, `%LUA%`, `%GameFilterTCP%`, `%YoutubeWSProfile%` и т.д.) и превращает вызов `winws2.exe` в вызов `nfqws2`. Порты из `--wf-tcp-out` / `--wf-udp-out` переносятся в правила nftables (очередь NFQUEUE).

## Что внутри

| Путь | Назначение |
|---|---|
| `general*.bat` | стратегии из апстрима Flowseal (не изменяются) |
| `lua/` | Lua-стратегии zapret2 + `wssize-retry.lua` (Youtube WS) |
| `lists/` | хостлисты и ipset-ы (в т.ч. пользовательские `*-user.txt`) |
| `bin/*.bin` | блобы фейков (fake QUIC/TLS/STUN и т.д.) |
| `bin/linux-*/nfqws2` | движок zapret2 для x86_64 / arm64 / arm / x86 |
| `service.sh` + `src/lib/` | лаунчер, CLI и интерактивное меню |
| `zapret-service.desktop` | ярлык для запуска меню двойным кликом |
| `packaging/` | unit systemd и хук NetworkManager |

Версии в этом репозитории: стратегии Flowseal `2.0.0` (commit `25e5ea9`), `nfqws2` из zapret2 `v1.0.9`.

## Требования

- Linux с systemd, root-права;
- `nft` (nftables) ≥ 1.0.1, `ip` (iproute2), `curl` (для `tune` и обновления ipset/hosts);
- ядро с NFQUEUE/conntrack (обычное десктопное ядро ≥ 5.15 подходит);
- опционально `yt-dlp` — для `service.sh tune` (проверка реального видеопотока).

## Установка

### Вариант 1. Из архива (как в оригинальном Flowseal, без git)

1. Скачайте `zapret-discord-youtube-linux.zip` со страницы [Releases](https://github.com/0xONI-R/zapret-discord-youtube-linux/releases) и распакуйте в любую папку.
2. Двойной клик по `zapret-service.desktop` — откроется терминал с интерактивным меню
   (в KDE первый раз может спросить разрешение запуска; то же самое можно запустить вручную:
   `./service.sh`, а если файл после распаковки потерял права на запуск — `bash service.sh`).
3. В меню выберите `1. Установить сервис` (попросит пароль sudo) и, при необходимости,
   `4. Стратегия` → нужный `general (*).bat`.

### Вариант 2. Через git

```bash
sudo git clone https://github.com/0xONI-R/zapret-discord-youtube-linux.git /opt/zapret-discord-youtube-linux
cd /opt/zapret-discord-youtube-linux
sudo ./service.sh install
```

`install` создаёт `/etc/systemd/system/zapret-discord-youtube-linux.service`, хук
`/etc/NetworkManager/dispatcher.d/90-zapret-dyl-iface`, включает сервис и запускает его.
Перед созданием unit выполняется `nfqws2 --dry-run` с текущей стратегией: если `nfqws2` не может
прочитать списки, установка отменяется с диагностикой, в которой указан конкретный блокирующий
каталог. `install` сам выставляет права внутри каталога установки (`a+rx` на каталог,
`chmod -R a+rX` на `lists/`, `lua/`, `bin/` и `a+rx` на `nfqws2`), но родительские каталоги
не трогает.

### Права на каталог установки (важно)

`nfqws2` после старта сбрасывает привилегии (UID 2147483647), поэтому каталог установки,
подкаталоги `lua/`, `lists/`, `bin/` и **все родительские каталоги** должны быть доступны
на чтение/вход всем пользователям. Если репозиторий лежит в `/root/...` (обычно `/root` имеет
права `700`), `nfqws2` не сможет открыть `lists/list-google.txt` и другие списки, даже если
сервис запущен от root. Используйте `/opt/zapret-discord-youtube-linux` (родитель `/opt` — `755`).

Если блокирует `/root` — не открывайте его (`chmod o+x /root` создаёт риск для всей системы),
а перенесите каталог в `/opt`. Если блокирует другой родительский каталог, например
`/home/<user>` с правами `700`, можно выполнить `chmod o+x /home/<user>` (или также перенести
в `/opt`). Проверить доступность пути можно пунктом меню `12. Диагностика` (строка
«доступ к каталогу») либо `namei -l /opt/zapret-discord-youtube-linux/lists/list-google.txt`.

## Интерактивное меню

`./service.sh` без аргументов (или двойной клик по `zapret-service.desktop`) открывает меню
в стиле `service.bat` из Flowseal: сверху текущая стратегия и статусы, ниже пункты:

```
  :: СЕРВИС   1. Установить/Переустановить сервис   2. Удалить сервис   3. Проверить статус
  :: НАСТРОЙКИ  4. Стратегия   5. Game Filter   6. YouTube WS   7. Интерфейс   8. IPSet Filter
  :: ОБСЛУЖИВАНИЕ  9. Обновить (git pull)   10. Автоподбор (tune)   11. Журнал   12. Диагностика
                  13. Обновить IPSet (Flowseal)   14. Обновить Hosts (Flowseal)
  0. Выход
```

Если меню запущено не от root — оно само перезапустится через `sudo` (или `pkexec`).

## Команды

```bash
./service.sh status                       # сервис + правила + youtube-ws
./service.sh strategy list                # список стратегий (*.bat)
./service.sh strategy set "FAKE TLS AUTO" # выбрать (по вхождению в имя)
./service.sh strategy show                # итоговая команда nfqws2 (для отладки)
./service.sh interface auto               # интерфейс перехвата (по умолчанию auto)
./service.sh gamefilter enable --mode all --tcp 1024-65535 --udp 1024-65535
./service.sh gamefilter disable
./service.sh youtube-ws status
./service.sh youtube-ws set ws-disorder   # disabled | ws-fake | ws-disorder | ws-disorder2
./service.sh ipset status                 # режим IPSet-фильтра и число строк
./service.sh ipset set loaded             # loaded | none | any
./service.sh ipset update                 # скачать свежий ipset из Flowseal (бэкап текущего)
./service.sh hosts update                 # скачать hosts-список Flowseal в lists/hosts-flowseal.txt
./service.sh tune                         # автоподбор стратегии
./service.sh tune --strategies "general (FAKE TLS AUTO)" "general (ALT)"   # только указанные
./service.sh update                       # git pull + перезапуск (сброс upstream-путей)
./service.sh logs [-f]
sudo ./service.sh uninstall
```

### `conf.env`

```ini
interface=auto                 # auto — интерфейс default-маршрута, либо имя (eth0, wlan0...)
strategy=general (FAKE TLS AUTO).bat
qnum=200                       # номер очереди NFQUEUE
fwmark=0x40000000              # метка своих пакетов (защита от зацикливания)
max_pkt_out=12                 # сколько первых пакетов соединения отдавать в nfqws2
max_pkt_in=12                  # сколько первых ответных пакетов
ipset_mode=loaded              # loaded | none | any (сохраняется командами ipset; режим также определяется по содержимому ipset-all.txt)
```

### IPSet-фильтр и hosts

`lists/ipset-all.txt` — список IP/CIDR для `--ipset=` (используется профилями IP QUIC, IP TLS, GameFilter TCP/UDP).
Режим определяется по содержимому файла, как в `service.bat` Flowseal:

- `loaded` — реальный список (33 тыс. подсетей из Flowseal), фильтр работает по нему;
- `none` — заглушка `203.0.113.113/32`;
- `any` — пустой файл.

`./service.sh ipset set <режим>` (пункт меню `8. IPSet Filter`) переключает режим: перед переходом
`loaded → none` список сохраняется в `lists/ipset-all.txt.backup`, обратный переход восстанавливает его из бэкапа.
Выбор дублируется в `conf.env` (`ipset_mode`).

`./service.sh ipset update` (пункт меню `13`) скачивает свежий
`.service/ipset-service.txt` из Flowseal, проверяет, что это действительно список CIDR, делает бэкап
текущего списка и заменяет `lists/ipset-all.txt`; при сетевой/HTTP-ошибке текущий файл не меняется.
`./service.sh hosts update` (пункт меню `14`) скачивает `.service/hosts` Flowseal в
`lists/hosts-flowseal.txt` (с бэкапом предыдущего файла) и проверяет, совпадают ли первая/последняя
записи с `/etc/hosts`; сам `/etc/hosts` не изменяется — при необходимости допишите записи вручную.
После `ipset set`/`ipset update` активный сервис перезапускается автоматически.

### Автоподбор (`tune`)

`sudo ./service.sh tune` перебирает стратегии: для каждой перезапускает сервис и проверяет
открытие `www.youtube.com`, `redirector.googlevideo.com` и (если установлен `yt-dlp`) реальную
выдачу видеопотока (`Range: 0-200000`). Лучшая по баллам стратегия применяется.
Прогресс выводится построчно; полный проход по 24 стратегиям занимает несколько минут.

Чтобы проверить только выбранные стратегии, передайте их имена (в кавычках — в именах есть
пробелы) одним или несколькими аргументами, либо через запятую:

```bash
sudo ./service.sh tune --strategies "general (FAKE TLS AUTO)" "general (ALT)"
sudo ./service.sh tune --strategies "general (FAKE TLS AUTO),general (ALT2)"
```

Имена ищутся как в `strategy set` (точное/без учёта регистра/по вхождению). Если прервать
`tune` по Ctrl-C (или SIGTERM), прежняя стратегия из `conf.env` восстанавливается и сервис
перезапускается — случайная промежуточная стратегия не останется.

## Как это устроено

1. `service.sh run` (вызывается из systemd): читает `conf.env`, разбирает выбранный `.bat`,
   создаёт таблицу `inet zapretdyl` и делает `exec nfqws2 --qnum=... --fwmark=... <аргументы из .bat>`.
2. nftables (схема POSTNAT из документации zapret2):
   - `chain postnat` (hook postrouting, приоритет 101): первые `max_pkt_out` пакетов потоков
     на портах стратегии (TCP/UDP) + FIN/RST → `queue num <qnum> bypass`;
   - `chain pre` (hook prerouting): первые `max_pkt_in` ответных пакетов + SYN/ACK, FIN/RST;
   - `chain predefrag` (hook output, приоритет -401): `notrack` для пакетов с меткой `fwmark`;
   - `net.netfilter.nf_conntrack_tcp_be_liberal=1` на время работы: прежнее значение
     сохраняется в `/run/zapret-dyl.conntrack_be_liberal` и возвращается при остановке/
     удалении сервиса (`service.sh firewall-down`, вызывается из `ExecStopPost`).
3. Перехват привязан к интерфейсу: `interface=auto` — это интерфейс маршрута по умолчанию
   на момент старта. При смене (Wi-Fi ↔ Ethernet) хук NetworkManager
   `90-zapret-dyl-iface` вызывает `service.sh iface-check` и сервис перезапускается.
   Лог хука `/var/log/zapret-discord-youtube-linux.log` ротируется конфигом
   `/etc/logrotate.d/zapret-discord-youtube-linux` (ставится и удаляется вместе с сервисом).
4. `utils/game_filter.enabled` и `utils/youtube_ws.enabled` — те же файлы-переключатели,
   что и в Windows-версии, формат совместим.

## Отличия от Windows-версии Flowseal

- `winws2.exe` + WinDivert заменены на `nfqws2` + nftables;
- `service.bat` (меню, установка службы, диагностика, `ipset_switch`, обновление hosts/ipset) заменён на
  `service.sh` + `src/lib/menu.sh` + `src/lib/ipset.sh` (команды `ipset status|set|update`, `hosts update`
  и пункты меню `8`, `13`, `14`); hosts-список скачивается в `lists/hosts-flowseal.txt`, `/etc/hosts`
  не изменяется;
- `--wf-tcp-empty`, `--wf-raw-part` и прочие фильтры WinDivert не переносятся: в Linux
  перехват идёт по портам через nftables, а `--wf-tcp-out/--wf-udp-out` используются
  для построения правил;
- диагностика Windows (WinDivert-конфликты, антивирусы, Discord cache и т.п.) не реализована.

## Обновление стратегий из апстрима

Стратегии, `lua/`, `lists/` и блобы `bin/*.bin` — файлы, которыми управляет апстрим Flowseal.
Скопируйте их из свежего клона Flowseal (включая `bin/*.bin` — без них новые `.bat` могут
ссылаться на отсутствующие блобы):

```bash
git clone --depth 1 https://github.com/Flowseal/zapret-discord-youtube.git /tmp/flowseal
cp /tmp/flowseal/*.bat .
cp /tmp/flowseal/lua/*.lua lua/
cp /tmp/flowseal/lists/*.txt lists/      # не перезаписывает *-user.txt (они не отслеживаются git)
cp /tmp/flowseal/bin/*.bin bin/
sudo ./service.sh restart
```

После такого копирования дерево репозитория грязное (отслеживаемые `.bat`, `lua/`, `lists/`,
`bin/*.bin` отличаются от HEAD), и `git pull --ff-only` может упасть. Перед pull нужно сбросить
эти пути к HEAD:

```bash
git checkout HEAD -- '*.bat' lua lists 'bin/*.bin'
```

`./service.sh update` делает это автоматически: перед `git pull --ff-only` он сбрасывает
локальные изменения именно в `*.bat`, `lua/`, `lists/` и `bin/*.bin` и печатает список
сброшенных файлов (локальные `*-user.txt`, `conf.env`, `utils/` не затрагиваются). Если pull
всё же не удался, проверьте `git status` — возможны локальные коммиты или правки в прочих файлах.
Пользовательский `ipset`/`hosts` лучше обновлять командами `service.sh ipset update` /
`hosts update`, а не копированием поверх `lists/`.

Новый `nfqws2` берётся из релиза [bol-van/zapret2](https://github.com/bol-van/zapret2/releases)
(`binaries/linux-<arch>/nfqws2`) и кладётся в `bin/linux-<arch>/nfqws2` (эти бинарники
`service.sh update` не сбрасывает). Если в новых `.bat` появятся новые переменные/опции
WinDivert — их нужно добавить в `strategy_parse` (`src/lib/strategy.sh`).

## Благодарности и лицензия

- [bol-van/zapret2](https://github.com/bol-van/zapret2) — nfqws2, Lua-библиотеки, блобы (MIT);
- [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) — стратегии, списки, `wssize-retry.lua` (MIT);
- [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) — идея и опыт Linux-обвязки для zapret1.

Лицензия — MIT (см. `LICENSE`). Лицензии сторонних компонентов (nfqws2, lua-библиотеки,
стратегии, списки) — в `THIRD_PARTY.md`. Проект не связан с Flowseal и bol-van; используйте на свой страх и риск и с соблюдением местных законов.
