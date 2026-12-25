# Сторонние компоненты и их лицензии

Собственные файлы этого репозитория (`service.sh`, `src/`, `packaging/`, документация)
распространяются по MIT — см. корневой [`LICENSE`](LICENSE). Ниже — компоненты,
взятые из апстримов, и подтверждение их лицензий.

## Сводка

| Компонент в репозитории | Источник | Лицензия |
|---|---|---|
| `bin/linux-{x86_64,x86,arm64,arm}/nfqws2` | [bol-van/zapret2](https://github.com/bol-van/zapret2) (релизы, `binaries/linux-<arch>/nfqws2`) | MIT |
| `lua/zapret-lib.lua`, `lua/zapret-antidpi.lua`, `lua/blobs.lua`, `lua/quic-upgrade.lua` | [bol-van/zapret2](https://github.com/bol-van/zapret2) / [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) | MIT |
| `lua/wssize-retry.lua` | [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) | MIT |
| `*.bat` (24 стратегии), `service.bat` | [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) | MIT |
| `lists/*.txt` (ipset, list-general и др.) | [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) | MIT |
| `bin/*.bin` (TLS/QUIC/STUN-блобы) | [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) | MIT |
| Идея Linux-обвязки для zapret1 | [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) | — (использован только опыт, код не копировался) |

## Источники лицензий (проверено 2026-12-25)

### bol-van/zapret2 — MIT

* В репозитории [bol-van/zapret2](https://github.com/bol-van/zapret2) отдельного файла
  `LICENSE` в корне и `docs/` **нет** (проверено по дереву `master`).
* Проект-предшественник [bol-van/zapret](https://github.com/bol-van/zapret) содержит
  [`docs/LICENSE.txt`](https://github.com/bol-van/zapret/blob/master/docs/LICENSE.txt) —
  стандартный текст MIT, `Copyright (c) 2016-2024 bol-van`.
* [`LICENSE.txt` Flowseal](https://github.com/Flowseal/zapret-discord-youtube/blob/main/LICENSE.txt)
  прямо указывает: «This repository contains binary files originating from the project by
  bol-van, available at https://github.com/bol-van/zapret/ (licensed under the MIT License)».
* Условия MIT требуют сохранять копирайт и текст разрешения — они включены в корневой `LICENSE`
  и в этот файл.

### Flowseal/zapret-discord-youtube — MIT

* [`LICENSE.txt`](https://github.com/Flowseal/zapret-discord-youtube/blob/main/LICENSE.txt):
  стандартный текст MIT, `Copyright (c) 2016-2026 bol-van`, `Copyright (c) 2024-2026 Flowseal`.
* В том же файле есть примечание про **WinDivert** (LGPLv3 или GPLv2) и бинарники
  `WinDivert.dll`/`WinDivert64.sys`/`winws2.exe` — это относится только к Windows-сборке.
  В Linux-порте WinDivert не используется: `winws2.exe` заменён на `nfqws2`, а вместо
  WinDivert-фильтра — nftables + NFQUEUE. Поэтому WinDivert в корневой лицензии этого
  репозитория не упоминается.

## Что изменено относительно Windows-версии

* Корневой `LICENSE` — чистый MIT (стандартный текст, детектируется как MIT/SPDX).
  Прежний `LICENSE.txt` был побайтной копией `LICENSE.txt` Flowseal вместе с разделом про
  WinDivert, из-за чего GitHub показывал лицензию как «Other/NOASSERTION».
* Условия третьих сторон (nfqws2, lua, `.bat`, `lists/`, `bin/*.bin`) вынесены в этот файл.
