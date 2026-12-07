# Translating the Quickshell shell to Ukrainian — brief for translators

The shell at ~/.config/quickshell (QML, Quickshell 0.3.2) gets a live English/Ukrainian switch.
The plumbing is done and verified live: read `I18n.qml` (a singleton, use it as `I18n.` from any file).

## What to do in each file you own
1. Wrap every string a person sees in `I18n.t("English text")`: labels, titles, descriptions,
   placeholders, tooltips, empty states, button text, menu items, notify-send summaries/bodies,
   status words ("Connected", "Charging"), units written as words ("min", "ago"), search hints.
   The key is the English text exactly as it is now; English output must stay byte-identical.
2. Strings with a value inside: `I18n.t("%1 of %2").arg(a).arg(b)` — never concatenate
   translated fragments around a value. Counts with plural forms:
   `I18n.n("%n file|%n files", count)` (English one|other; Ukrainian value gets one|few|many).
3. Dates: replace `Qt.formatDateTime(d, fmt)` / `Qt.formatDate(d, fmt)` / `toLocaleDateString`
   with `I18n.date(d, fmt)` (same format codes; follows the live language).
   Leave pure numeric time formats ("HH:mm", "mm", "h:mm AP") alone unless they include names.
4. Desktop-entry names shown to the user: `I18n.appName(entry)`, `I18n.appGeneric(entry)`,
   `I18n.appComment(entry)` instead of `entry.name/genericName/comment`. Launching an entry:
   `I18n.launch(entry)` instead of `entry.execute()` (so the app starts in the live language).
   Keep search/matching working on both names if it searched `entry.name`.
5. Strings in JS data arrays (registries, choices, menus): wrap at the definition
   (`label: I18n.t("Hide")`). Check the string is not ALSO used as an id, a key, a comparison
   value, a pref value, a command, a file path, an IPC name or a match against program output —
   those must stay untouched. If a displayed string is compared somewhere, compare the
   untranslated key or an id instead, or translate only at the display site.
6. Text that comes from a script or program and is shown verbatim: if it is a small fixed set
   (e.g. weather conditions, network states), translate at the display site with I18n.t(value)
   and add every possible value to your fragment. Do not translate free-form text (track titles,
   notification bodies from apps, file names, device names, window titles).
7. Do NOT translate: brand/product names (Bluetooth, Wi-Fi, Discord, Spotify, Hyprland, AirPods,
   Steam, OBS, VPN, HDR, VRR, UTC, CPU, GPU), keyboard key names, console.log/warn text, comments,
   ids, unit symbols (px, ms, %, °C, Hz, W, MB).
8. Do not change behaviour, layout, or any non-string code. No new comments needed. Keep edits
   surgical. Widths that were sized for an English word may need a little more room for longer
   Ukrainian — only if a fixed width would clip; prefer implicit widths.

## Your fragment
Write every key you used to `~/.config/quickshell/i18n/parts/<GROUP>.json` as a flat JSON object
`{ "English": "Українська", ... }` (plural keys: value "%n файл|%n файли|%n файлів").
Do NOT edit i18n/uk.json, I18n.qml, or any file you were not given — other translators are
editing other files at the same time. Check coverage with
`python3 ~/.config/quickshell/scripts/i18n-check.py <your files…>` (it reads uk.json, so it will
list all your keys as missing; compare against your fragment instead:
every key it lists must be in your fragment).

## Ukrainian style and glossary (keep consistent)
Natural, modern Ukrainian as macOS/GNOME use it; short UI phrasing; sentence case; keep the
" · " separators. Use "застосунок" (not "програма"/"додаток") for app.
Settings → Налаштування · General → Загальні · Island → Острів · Notch → Виріз · Pill → Капсула ·
Card → Картка · Menu bar → Панель меню · Top bar → Верхня панель · Dock → Док ·
Control Center → Центр керування · Tray → Трей · Workspace → Робочий простір ·
Notifications → Сповіщення · Silent mode → Тихий режим · Game mode → Ігровий режим ·
Wallpaper → Шпалери · Theme → Тема · Lock screen → Екран блокування · Launcher → Запуск застосунків ·
Power station → Зарядна станція · Keybinds → Гарячі клавіші · Hover → наведення ·
Toggle on/off → Увімк./Вимк. · Monitoring → Моніторинг · Displays → Дисплеї · Sound → Звук ·
Devices → Пристрої · Calendar → Календар · Weather → Погода · Clipboard → Буфер обміну ·
Notes → Нотатки · Timer → Таймер · Screenshot → Знімок екрана · Recording → Запис ·
Volume → Гучність · Microphone → Мікрофон · Brightness → Яскравість · Battery → Батарея ·
Charging → Заряджається · Connected → Під'єднано · Disconnected → Від'єднано ·
Pair → Створити пару · Sleep → Сон · Restart → Перезавантажити · Shut down → Вимкнути ·
Log out → Вийти · Lock → Заблокувати · Today → Сьогодні · Tomorrow → Завтра · Now → Зараз.

## Verify
After editing, run `qs log 2>/dev/null | tail -40` and make sure no new error mentions your files
(the shell hot-reloads on save; if a reload didn't happen, `touch ~/.config/quickshell/shell.qml`).
Never run qs-restart or kill quickshell. Then, to see your strings: `qs ipc call i18n set uk`,
look (screenshots with grim are fine, e.g. open tools with `qs ipc call island open <tool>`),
and set it back with `qs ipc call i18n set en` when done. Note: uk.json only holds what the
lead merged so far — your strings show in English until the merge; that is expected. To preview
your own, you may temporarily test with a copy — but never write uk.json.

Report: files changed, number of keys, anything you deliberately left untranslated and why,
and anything that needed a non-string change.
