# omarchy-settings

Мои личные настройки [Omarchy](https://omarchy.org/) в одном репозитории,
которые ставятся на свежую систему одной командой.

Раньше репозиторий назывался `omarchy-universal-clipboard-fix`. Фикс
universal copy/paste никуда не делся — теперь это модуль
`modules/10-clipboard-fix.sh`.

## Быстрый старт

На свежей Omarchy:

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-settings/main/install.sh | bash
```

Скрипт склонирует репозиторий в `~/.local/share/omarchy-settings` и применит
настройки. Если хочется сначала посмотреть или работать из клона:

```console
git clone https://github.com/ferlhd/omarchy-settings.git
cd omarchy-settings
./install.sh --dry-run
./install.sh
```

`install.sh` можно запускать повторно: одинаковые файлы не трогаются, а всё
остальное перед заменой уходит в резервную копию.

На свежей системе первому запуску нужен интернет и несколько минут: модуль
bypass ставит bypass-omarchy и спрашивает URL подписки omavpn скрытым вводом
(или берёт его из `OMAVPN_SUB_URL`), затем модуль Superwhisper скачивает около
3 ГБ моделей и собирает `transcribe-cli` с Vulkan. Повторные запуски
пропускают всё, что уже установлено.

## Что применяется

Содержимое `settings/` повторяет структуру `$HOME`:

| Область | Файлы |
| --- | --- |
| Hyprland | `~/.config/hypr/hyprland.lua`, `bindings.lua`, `input.lua`, `monitors.lua`, `looknfeel.lua`, `autostart.lua`, `keymap.xkb`, `xdph.conf`, `hyprsunset.conf` |
| Omarchy shell | `~/.config/omarchy/shell.json`, `shell.toml`, `extensions/omarchy-menu.jsonc`, `keyboard-layouts`, `caps-lock.conf`, `branding/`, `hooks/theme-set.d/10-owe-sync` |
| Caps Lock | `~/.config/omarchy/caps-lock.conf`, привязка `<CAPS>` в `keymap.xkb` и `input.lua` |
| Терминалы | foot, Alacritty, Kitty, Ghostty |
| Shell и TUI | `.bashrc`, Starship, tmux, btop, Neovim |
| Ввод | раскладка `us,ru`, настройки Fcitx5 |
| Интеграция с системой | MIME-обработчики, флаги Chrome/Chromium, порталы, правила WirePlumber |

Модуль `10-clipboard-fix.sh` переназначает `Super+A/C/V/X` на физические
кейкоды, чтобы universal copy/paste работал при включённой русской (или любой
другой нелатинской) раскладке. Он идемпотентен и заменяет блок, оставшийся от
старого отдельного установщика.

Модуль `20-caps-lock.sh` закрепляет **Caps Lock как переключатель раскладки**:
`<CAPS>` отображается в `ISO_Next_Group`, поэтому Caps Lock переключает `us` и
`ru` из `~/.config/omarchy/keyboard-layouts` и никогда не работает как Caps
Lock — даже с Shift. Настройка записана в
`~/.config/omarchy/caps-lock.conf` (`CAPS_LOCK_MODE=layout`). Модуль также
возвращает ссылку на `keymap.xkb` в `input.lua`, если её сбросил
`omarchy refresh hyprland`. Если меняешь список раскладок, перегенерируй
`keymap.xkb` по инструкции в его заголовке — строку `<CAPS>` модуль восстановит.

Модуль `25-bypass.sh` выполняется первым и ставит **bypass-omarchy / omavpn**
(панель «Обходы», VPN/TUN, zapret2, Re:filter и мост Telegram). На свежей
машине без него ненадёжно доступны загрузки Superwhisper и Hugging Face.

- Репозиторий bypass-omarchy берётся из
  `ferlhd/VPN-TGWSProxy-Zapret-orchestrate` на закреплённом коммите
  `0b08946…` (переопределяется через `BYPASS_REPO_URL` / `BYPASS_REPO_REF`;
  `BYPASS_INSTALL_ARGS="--no-telegram"` или `"--no-zapret2"` передаются в его
  `install.sh`).
- URL подписки omavpn — секрет, он **не** хранится в этом репозитории. Если
  `~/.config/omavpn/subscription` отсутствует, модуль спрашивает URL скрытым
  вводом с терминала и сохраняет его с правами `0600`, либо берёт значение из
  `OMAVPN_SUB_URL`. Без терминала и без `OMAVPN_SUB_URL` установка
  останавливается с подсказкой.
- Установщик bypass может один раз спросить пароль sudo/polkit (TUN-caps, хуки,
  polkit-правило, при необходимости Telegram). После установки модуль ждёт
  `omavpn-agent`, при необходимости загружает подписку, поднимает VPN/TUN и
  проверяет, что он работает. Дальше загрузки Superwhisper идут через SOCKS-прокси
  bypass (`127.0.0.1:10808`) и активный TUN-маршрут.
- Если bypass-omarchy уже установлен, установщик пропускается; модуль только
  проверяет агент, подписку и VPN.

Запустить только bypass:

```console
./install.sh --only bypass
```

Модуль `26-bypass-routes.sh` после запуска bypass восстанавливает кастомные
маршруты доменов omavpn (`~/.config/omavpn/route_overrides.json`), чтобы на
свежей установке не настраивать их заново вручную. Он идемпотентен и
перезапускает VPN только если маршрут действительно изменился:

- **Напрямую (`direct`):** `reddit.com`, `redd.it`, `redditstatic.com`,
  `redditmedia.com`, `redditinc.com`, `reddithelp.com`, `redditblog.com`,
  `snooguts.net` — часть VPN-нод отдаёт Reddit `403 You've been blocked by
  network security`, а прямой путь работает.
- **Через VPN (`proxy`):** группа доменов YouTube (`youtube.com`, `youtu.be`,
  `ytimg.com`, `googlevideo.com`, `ggpht.com`, `youtube-nocookie.com`,
  `youtubekids.com`, `youtubegaming.com`, `youtubeeducation.com`,
  `youtubemusic.com`, `ytstatic.com`), `discord.com`, `api.telegram.org`,
  Superwhisper (`superwhisper.com`, `api.superwhisper.com`,
  `models.superwhisper.com`) и Hugging Face (`huggingface.co`,
  `us.aws.cdn.hf.co`).
- `youtubei.googleapis.com` и `youtube.googleapis.com` всегда идут через VPN
  по встроенному правилу bypass-omarchy `ALWAYS_PROXY_DOMAINS`, оверрайды для
  них не нужны.

Запустить только восстановление маршрутов:

```console
./install.sh --only bypass-routes
```

Модуль `30-superwhisper-local.sh` настраивает полностью локальную диктовку на
русском и английском в Superwhisper:

- **GigaAM Multilingual v2 Q4_K_M** распознаёт русскую и смешанную речь
  (лучше окончания, `ё` и пунктуация, чем у Parakeet), язык определяется
  автоматически.
- **Parakeet Ultra Q4_K_M** заново распознаёт англоязычные фразы, чтобы
  английские слова оставались латиницей, а не превращались в «Окей», «Вэйт»,
  «Нот».
- **S1 Mini** в режиме Offline отвечает за очистку, пунктуацию и тон
  (`casual` … `formal`).
- `transcribe-cli` собирается из закреплённого коммита
  `handy-computer/transcribe.cpp` с Vulkan; если не хватает `cmake`, `gcc` или
  `shaderc`, они ставятся через `omarchy-pkg-add`. Vulkan-Headers и
  SPIRV-Headers скачиваются во временный каталог сборки и систему не трогают.
- Обёртка ASR-воркера лежит в `modules/assets/superwhisper-asr-gigaam.py` и
  устанавливается в `~/.local/bin/superwhisper-asr-gigaam`; systemd drop-in —
  `~/.config/systemd/user/superwhisper.service.d/10-superwhisper-local.conf`.

Модуль скачивает ~950 МБ дополнительных GGUF-моделей в
`~/.local/share/superwhisper/models/`, подготавливает штатные Offline-модели
Superwhisper, выбирает режим **Offline**, выставляет `language=en`
(намеренно: GigaAM сам определяет язык речи, а `en` не даёт Superwhisper
отключить S1 Mini для русского), `tone=semi-formal` и
`autoPasteEnabled=true`, перезапускает сервис и проверяет, что ASR- и
cleanup-воркеры готовы. Модуль идемпотентен. Запустить только его:

```console
./install.sh --only superwhisper-local
```

В интерфейсе и истории Superwhisper движок по-прежнему подписан как «Cohere
Transcribe + S1 Mini» — это косметика, потому что ASR-воркер переопределён.
Если Superwhisper не установлен, модуль ставит его через
`omarchy-install-dictation-superwhisper --background`.

## Как сохранять изменения обратно

Редактируй живые файлы в `~/.config` как обычно, затем переноси их обратно в
репозиторий:

```console
./capture.sh
git diff
git add -A
git commit -m "Update settings"
git push
```

Чтобы начать отслеживать новый файл или каталог:

```console
./capture.sh --add ~/.config/some-app/config.toml
```

`capture.sh` обновляет все файлы, которые уже есть в `settings/`. Перед
сохранением `bindings.lua` он вырезает блок clipboard-фикса: этим блоком
управляет модуль, а не сохранённый dotfile.

## Опции

| Команда | Что делает |
| --- | --- |
| `./install.sh` | Применить все настройки и выполнить модули |
| `./install.sh --dry-run` | Показать изменения, ничего не записывая |
| `./install.sh --link` | Симлинки вместо копирования (файлы, которые правят модули, копируются) |
| `./install.sh --no-modules` | Только скопировать настройки, без `modules/` |
| `./install.sh --only clipboard-fix` | Выполнить только подходящие модули |
| `./install.sh --list` | Показать список файлов и модулей |
| `./install.sh --no-reload` | Не перезагружать Hyprland и shell |
| `./capture.sh` | Сохранить текущие версии из `$HOME` обратно в репозиторий |

Резервные копии лежат в
`${XDG_STATE_HOME:-~/.local/state}/omarchy-settings/backups/<timestamp>/`
с теми же путями, что и в `$HOME`. Для восстановления просто скопируй файл
обратно; ничего не удаляется.

## Заметки

- Проверено на Omarchy 4.6.0 / Hyprland 0.57.2.
- `omarchy refresh hyprland` сбрасывает `~/.config/hypr/bindings.lua`; после
  этого запусти `./install.sh` (или модуль clipboard-фикса) снова.
- Часть настроек зависит от машины: выбор мониторов, настройки monitor panel,
  правило WirePlumber для колонок KEF и виджеты в `shell.json`. Убери или
  поправь то, что не подходит другой машине.
- `shell.json` ссылается на необязательные виджеты
  `io.github.blazeeers.omavpn` и `superwhisper.panel`. Их нужно ставить
  отдельно, если нужен точно такой же бар.
- Токены, ключи и кэши приложений здесь не хранятся. Перед коммитом нового
  файла через `capture.sh --add` проверь, нет ли в нём секретов.
- Фикс clipboard обходит ограничение резолвера Hyprland 0.57. После исправления
  в upstream он не ломается, но модуль можно убрать.

## Лицензия

MIT
