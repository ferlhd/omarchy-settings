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
