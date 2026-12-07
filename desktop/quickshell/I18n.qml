pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The shell's language. Every visible string goes through t()/n(), and every
// date through date(), so a language change re-renders the whole shell at
// once: QML re-evaluates any binding that called these, because they read
// `lang` and `dict`.
//
// English is the source language: the keys of i18n/uk.json are the English
// strings exactly as written in the QML. A missing key falls back to
// English, so an untranslated string is never blank.
//
// The language lives in island-prefs.json (`language`); Settings → General
// writes it, `qs ipc call i18n set uk|en` too. Each change (and shell start)
// runs scripts/lang-switch.sh --env, which moves LANG for everything
// launched from now on: systemd user units, D-Bus activation, Hyprland's
// own env (keybinds) and the next login. Apps the shell launches get the
// env directly through launch(), because the shell's own process env is
// fixed at start.
Singleton {
    id: root

    readonly property var languages: [
        { id: "en", label: "English", locale: "en_US" },
        { id: "uk", label: "Українська", locale: "uk_UA" }
    ]

    readonly property string lang: {
        const l = IslandState.cfg.language;
        return l === "uk" ? "uk" : "en";
    }
    readonly property bool en: root.lang === "en"
    property var dict: ({})
    property var apps: ({})

    readonly property var locale: Qt.locale(root.lang === "uk" ? "uk_UA" : "en_US")

    readonly property var env: {
        const loc = root.lang === "uk" ? "uk_UA.UTF-8" : "en_US.UTF-8";
        const o = { LANGUAGE: root.lang === "uk" ? "uk:en_US:en" : "en_US:en" };
        for (const k of ["LANG", "LC_ADDRESS", "LC_IDENTIFICATION", "LC_MEASUREMENT", "LC_MONETARY",
                         "LC_NAME", "LC_PAPER", "LC_TELEPHONE", "LC_TIME", "LC_MESSAGES"])
            o[k] = loc;
        o.LC_NUMERIC = "en_US.UTF-8";
        return o;
    }

    function t(s) {
        if (root.en || s === undefined || s === null || s === "") return s;
        const v = root.dict[s];
        if (v === undefined) return s;
        return Array.isArray(v) ? v[v.length - 1] : v;
    }

    // The same English word with two meanings ("Clear" the button, "Clear"
    // the sky) gets a context: key "weather::Clear". Falls back to t(s).
    function c(ctx, s) {
        if (root.en || s === undefined || s === null || s === "") return s;
        const v = root.dict[ctx + "::" + s];
        return v === undefined ? root.t(s) : v;
    }

    // "5m ago" / "3h ago" / "16 Nov" from a unix time in seconds.
    function ago(ts) {
        const age = Date.now() / 1000 - ts;
        if (age < 3600) return root.t("%1m ago").arg(Math.floor(age / 60));
        if (age < 86400) return root.t("%1h ago").arg(Math.floor(age / 3600));
        return root.date(new Date(ts * 1000), "dd MMM");
    }

    // English weekday abbreviations inside program output ("Mon 05:42")
    // become the live language's short day names.
    function weekdays(s) {
        if (root.en || !s) return s;
        const names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        return s.replace(/\b(Sun|Mon|Tue|Wed|Thu|Fri|Sat)\b/g,
                         m => root.locale.dayName(names.indexOf(m), Locale.ShortFormat));
    }

    // Plural-aware: key "%n file|%n files", uk value "%n файл|%n файли|%n файлів"
    // (one|few|many). %n is replaced by the count.
    function n(key, count) {
        let forms;
        if (root.en) forms = key.split("|");
        else {
            const v = root.dict[key];
            forms = (v === undefined ? key : (Array.isArray(v) ? v.join("|") : v)).split("|");
        }
        let i;
        if (forms.length >= 3) {
            const a = Math.abs(count) % 100, b = a % 10;
            i = b === 1 && a !== 11 ? 0 : (b >= 2 && b <= 4 && (a < 12 || a > 14) ? 1 : 2);
        } else i = Math.abs(count) === 1 ? 0 : forms.length - 1;
        return forms[Math.min(i, forms.length - 1)].replace(/%n/g, String(count));
    }

    // Qt.formatDateTime uses the locale the shell started with; this follows
    // the live language. Format codes as in Qt.formatDateTime.
    function date(d, fmt) {
        if (!d) return "";
        return root.locale.toString(d instanceof Date ? d : new Date(d), fmt);
    }

    // Desktop entries are parsed once with the locale the shell started in,
    // so their localised Name[uk] is read separately by scripts/app-names.py.
    function appName(entry) {
        if (!entry) return "";
        if (!root.en) {
            const a = root.apps[entry.id];
            if (a && a.name) return a.name;
        }
        return entry.name;
    }
    function appGeneric(entry) {
        if (!entry) return "";
        if (!root.en) {
            const a = root.apps[entry.id];
            if (a && a.generic) return a.generic;
        }
        return entry.genericName;
    }
    function appComment(entry) {
        if (!entry) return "";
        if (!root.en) {
            const a = root.apps[entry.id];
            if (a && a.comment) return a.comment;
        }
        return entry.comment;
    }

    // Starts a desktop entry (or one of its actions) with the live language's
    // env. Terminal apps keep execute(), which wraps them in the terminal.
    function launch(entry) {
        if (!entry) return;
        if (entry.runInTerminal || !entry.command || entry.command.length === 0) {
            entry.execute();
            return;
        }
        root.exec(entry.command, entry.workingDirectory);
    }
    // execDetached's object form is refused by Quickshell 0.3.2 ("Could not
    // convert argument 0 … to ProcessContext"), so a Process carries the env.
    function exec(command, cwd) {
        detached.command = command;
        detached.workingDirectory = cwd || Quickshell.env("HOME");
        detached.environment = root.env;
        detached.startDetached();
    }
    Process { id: detached }

    function set(l) {
        if (l !== "en" && l !== "uk") return;
        IslandState.setPref("language", l);
    }

    onLangChanged: root.sync()
    Component.onCompleted: root.sync()
    function sync() {
        if (!IslandState.prefsReady) return;
        Quickshell.execDetached([Quickshell.shellDir + "/scripts/lang-switch.sh", "--env", root.lang]);
        if (!root.en) appNames.running = true;
    }
    readonly property bool prefsReady: IslandState.prefsReady
    onPrefsReadyChanged: root.sync()

    FileView {
        path: Quickshell.shellDir + "/i18n/uk.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.dict = JSON.parse(text()); }
            catch (e) { console.warn("i18n: uk.json does not parse:", e); }
        }
    }

    Process {
        id: appNames
        command: ["python3", Quickshell.shellDir + "/scripts/app-names.py", root.lang]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.apps = JSON.parse(this.text); }
                catch (e) { console.warn("i18n: app-names.py output does not parse:", e); }
            }
        }
    }

    IpcHandler {
        target: "i18n"
        function set(l: string): void { root.set(l); }
        function toggle(): void { root.set(root.en ? "uk" : "en"); }
        function get(): string { return root.lang; }
        // Starts a desktop entry by id in the live language, as the dock does.
        function launch(id: string): string {
            const e = DesktopEntries.byId(id);
            if (!e) return "no entry " + id;
            root.launch(e);
            return "ok";
        }
    }
}
