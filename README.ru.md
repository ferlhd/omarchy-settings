# omarchy-universal-clipboard-fix

Исправляет **Super+C / Super+V** (и **Super+A / Super+X**) в Omarchy, когда
включена нелатинская раскладка — русская, украинская, болгарская, греческая и т.д.

## Симптом

В зависимости от активного окна на каждое нажатие появляется одно или два
уведомления:

```
Runtime error in lua:
=[C]:-1: send_key_state: key not found
```

…и ничего не копируется и не вставляется.

## Причина

Штатные бинды universal copy/paste в Omarchy
(`/usr/share/omarchy/default/hypr/bindings/clipboard.lua`) отправляют **имена
keysym**:

```lua
o.bind("SUPER + C", "Universal copy", universal_clipboard_shortcut("CTRL", "C", "CTRL SHIFT", "C"))
o.bind("SUPER + V", "Universal paste", o.universal_paste)
```

Hyprland 0.57 ищет code для keysym (`src/keybinds/Resolver.cpp`), перебирая
кейкоды и сравнивая с символом, который даёт **текущая активная группа
раскладки**. В русской группе клавиши C и V дают `Cyrillic_es` / `Cyrillic_em`,
поэтому ни один кейкод не совпадает с `c` / `v` и dispatch падает с
`key not found`.

Воспроизведение без клавиатуры (выбрана русская раскладка):

```console
$ hyprctl dispatch "hl.dsp.send_key_state({mods='CTRL', key='C', state='down'})"
error: =[C]:-1: send_key_state: key not found

$ hyprctl dispatch "hl.dsp.send_key_state({mods='CTRL', key='code:54', state='down'})"
ok
```

## Что делает фикс

Скрипт переопределяет Super+A/C/V/X так, чтобы они отправляли **физические
кейкоды** вместо имён keysym. Значения `code:` резолвер возвращает как есть,
поэтому фикс работает в любой группе раскладки. В терминалах по-прежнему
Ctrl+Shift+C/V, в остальных окнах Ctrl+C/V, а `o.universal_paste` продолжает
работать для скриптов, которые вызывают `hyprctl dispatch 'o.universal_paste'`.

## Установка

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-universal-clipboard-fix/main/install.sh | bash
```

или из клона:

```console
./install.sh
```

Скрипт дописывает в `~/.config/hypr/bindings.lua` один помеченный блок (сначала
делает резервную копию), перезагружает Hyprland и проверяет
`hyprctl configerrors`. Повторный запуск заменяет блок, а не дублирует его.

Чтобы применять фикс при установке Omarchy, добавьте строку с `curl` в свой
post-install-скрипт или скрипт первого входа.

## Удаление

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-universal-clipboard-fix/main/install.sh | bash -s -- --uninstall
```

или `./install.sh --uninstall`. Блок удаляется, возвращаются штатные бинды
Omarchy (резервная копия остаётся рядом с `bindings.lua`).

## Заметки

- Проверено на Omarchy 4.6.0 / Hyprland 0.57.2.
- Предполагается стандартная evdev-раскладка, где A/X/C/V — это XKB-кейкоды
  38/53/54/55. Для переназначенных клавиатур (например, Dvorak) нужны свои.
- `omarchy refresh hyprland` сбрасывает `bindings.lua` — после этого запустите
  скрипт снова.
- Настоящий баг в Hyprland: резолвер должен искать keysym по всем группам и
  уровням раскладки, а не только в активном состоянии. Когда это исправят
  апстримом, блок можно удалить (или оставить — он остаётся рабочим).

## Лицензия

MIT
