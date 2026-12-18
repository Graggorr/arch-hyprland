import QtQuick
import Quickshell
import Quickshell.Io

// The emoji keyboard, as an island face tool (Super+period, `island toggle
// emoji`). It opens on the focused monitor and the same key closes it.
//
// Picking an emoji types it into the window that had focus with wtype — the
// virtual-keyboard protocol, so the clipboard is left alone — and the card
// stays open for more until it is closed by hand. Ctrl+Enter or a right
// click copies instead.
//
// The list is GTK's own emoji chooser data (English names plus the Ukrainian
// gresource for search), turned into JSON by scripts/emoji-data.py the first
// time the cache is missing. Everything is drawn in Apple Color Emoji.
Item {
    id: root

    property var theme

    readonly property string dataFile: Quickshell.env("HOME") + "/.cache/quickshell/emoji.json"
    readonly property string emojiFont: "Apple Color Emoji"

    property var all: []
    property var byGroup: []
    property string query: ""
    // -1 is the recent row; 0..8 follow GTK's groups minus "components".
    property int group: recentStore.recent.length > 0 ? -1 : 0
    property int selected: 0
    property string flash: ""
    property bool copied: false
    property int hovered: -1

    readonly property var groups: [
        { id: -1, e: "🕘", name: I18n.t("Recent") },
        { id: 0, e: "😀", name: I18n.t("Smileys & emotion") },
        { id: 1, e: "👋", name: I18n.t("People & body") },
        { id: 2, e: "🐻", name: I18n.t("Animals & nature") },
        { id: 3, e: "🍔", name: I18n.t("Food & drink") },
        { id: 4, e: "✈️", name: I18n.t("Travel & places") },
        { id: 5, e: "⚽", name: I18n.t("Activities") },
        { id: 6, e: "💡", name: I18n.t("Objects") },
        { id: 7, e: "❤️", name: I18n.t("Symbols") },
        { id: 8, e: "🏁", name: I18n.t("Flags") }
    ]

    readonly property var shown: {
        if (root.query !== "") {
            const qv = IslandState.searchVariants(root.query);
            const out = [];
            for (let i = 0; i < root.all.length && out.length < 300; i++)
                if (IslandState.searchHit(root.all[i].k, qv)) out.push(root.all[i]);
            return out;
        }
        if (root.group === -1) {
            const names = {};
            for (let i = 0; i < root.all.length; i++) names[root.all[i].e] = root.all[i].n;
            return recentStore.recent.map(e => ({ e: e, n: names[e] || "" }));
        }
        return root.byGroup[root.group] || [];
    }
    onShownChanged: root.selected = 0

    readonly property int cols: Math.max(1, Math.floor(grid.width / 42))

    // ── data ──────────────────────────────────────────────────────
    FileView {
        id: dataView
        path: root.dataFile
        onLoaded: root.ingest(dataView.text())
        onLoadFailed: genProc.running = true
    }
    Process {
        id: genProc
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/emoji-data.py", root.dataFile]
        onExited: dataView.reload()
    }
    function ingest(txt) {
        try {
            const list = JSON.parse(txt);
            const by = [];
            for (let i = 0; i < list.length; i++) {
                const g = list[i].g;
                if (!by[g]) by[g] = [];
                by[g].push(list[i]);
            }
            root.all = list;
            root.byGroup = by;
        } catch (e) { root.all = []; }
    }

    FileView {
        id: recentView
        path: Quickshell.env("HOME") + "/.local/state/quickshell/emoji-recent.json"
        onLoadFailed: (error) => { if (error === FileViewError.FileNotFound) writeAdapter(); }
        JsonAdapter {
            id: recentStore
            property var recent: []
        }
    }
    function remember(e) {
        const r = [e].concat(recentStore.recent.filter(x => x !== e)).slice(0, 40);
        recentStore.recent = r;
        recentView.writeAdapter();
    }

    // ── actions ───────────────────────────────────────────────────
    // The card stays open: the first pick pins it, which drops its focus
    // grab and hands the keyboard back to the window you were typing in, so
    // wtype lands there (after a beat, the first time, for focus to move).
    // A pinned popup never takes the keyboard on click, so later picks go
    // straight through. Clicking the search field takes the keyboard back.
    property bool released: false
    function pick(i, copyOnly) {
        if (i < 0 || i >= root.shown.length) return;
        const e = root.shown[i].e;
        root.remember(e);
        if (copyOnly) {
            Quickshell.execDetached(["wl-copy", "--", e]);
            root.copied = true;
            root.flash = e;
            flashOff.restart();
            return;
        }
        const wait = root.released ? "0.03" : "0.2";
        root.released = true;
        IslandState.pinRequested(true);
        Quickshell.execDetached(["bash", "-c", "sleep " + wait + "; exec wtype -- \"$1\"", "emoji", e]);
        root.flash = e;
        flashOff.restart();
    }
    function takeKeyboard() {
        if (!root.released) return;
        root.released = false;
        IslandState.pinRequested(false);
    }
    Timer { id: flashOff; interval: 900; onTriggered: { root.flash = ""; root.copied = false; } }

    function move(d) {
        const n = root.shown.length;
        if (n === 0) return;
        root.selected = Math.max(0, Math.min(n - 1, root.selected + d));
        grid.positionViewAtIndex(root.selected, GridView.Contain);
    }
    function stepGroup(d) {
        let i = root.groups.findIndex(g => g.id === root.group) + d;
        if (i < 0) i = root.groups.length - 1;
        if (i >= root.groups.length) i = 0;
        root.setGroup(root.groups[i].id);
    }
    function setGroup(id) {
        search.text = "";
        root.group = id;
        grid.positionViewAtBeginning();
        search.forceActiveFocus();
    }

    function reload() {
        search.text = "";
        root.query = "";
        root.group = recentStore.recent.length > 0 ? -1 : 0;
        root.selected = 0;
        root.released = false;
        search.forceActiveFocus();
    }

    // ── layout ────────────────────────────────────────────────────
    Column {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        Rectangle {
            width: parent.width
            height: 34
            radius: 12
            color: Qt.alpha(root.theme.on_surface, 0.07)
            border.width: 1
            border.color: search.activeFocus ? Qt.alpha(root.theme.primary, 0.4) : "transparent"

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0349}"
                font.family: root.theme.fontMono
                font.pixelSize: 15
                color: root.theme.primary
            }

            TextInput {
                id: search
                anchors.left: parent.left
                anchors.leftMargin: 36
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                onTextChanged: root.query = text.trim()
                color: root.theme.on_surface
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(14)
                selectionColor: Qt.alpha(root.theme.primary, 0.35)
                selectByMouse: true
                clip: true

                TapHandler { onTapped: { root.takeKeyboard(); search.forceActiveFocus(); } }

                Text {
                    anchors.fill: parent
                    visible: search.text === ""
                    text: I18n.t("Search emoji…")
                    color: Qt.alpha(root.theme.on_surface_variant, 0.70)
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(14)
                    verticalAlignment: Text.AlignVCenter
                }

                Keys.onEscapePressed: (e) => { IslandState.closeCard(); e.accepted = true; }
                Keys.onReturnPressed: (e) => root.pick(root.selected, (e.modifiers & Qt.ControlModifier) !== 0)
                Keys.onEnterPressed: (e) => root.pick(root.selected, (e.modifiers & Qt.ControlModifier) !== 0)
                Keys.onLeftPressed: root.move(-1)
                Keys.onRightPressed: root.move(1)
                Keys.onUpPressed: root.move(-root.cols)
                Keys.onDownPressed: root.move(root.cols)
                Keys.onTabPressed: (e) => { root.stepGroup(1); e.accepted = true; }
                Keys.onBacktabPressed: (e) => { root.stepGroup(-1); e.accepted = true; }
            }
        }

        Row {
            id: tabs
            width: parent.width
            height: 32
            readonly property real cell: width / root.groups.length

            Repeater {
                model: root.groups
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: root.query === "" && root.group === modelData.id
                    width: tabs.cell
                    height: 32
                    radius: 10
                    color: on ? root.theme.secondary_container
                        : tabMouse.containsMouse ? Qt.alpha(root.theme.on_surface, 0.06) : "transparent"
                    opacity: modelData.id === -1 && recentStore.recent.length === 0 ? 0.35 : 1

                    Text {
                        anchors.centerIn: parent
                        text: modelData.e
                        font.family: root.emojiFont
                        font.pixelSize: 22
                    }
                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.setGroup(modelData.id)
                    }
                }
            }
        }

        GridView {
            id: grid
            width: parent.width
            height: parent.height - 34 - 32 - footer.height - 30
            clip: true
            cellWidth: width / root.cols
            cellHeight: 42
            boundsBehavior: Flickable.StopAtBounds
            model: root.shown

            ScrollBar { flick: grid; theme: root.theme }

            delegate: Item {
                required property var modelData
                required property int index
                width: grid.cellWidth
                height: grid.cellHeight

                Rectangle {
                    anchors.centerIn: parent
                    width: 38
                    height: 38
                    radius: 10
                    color: root.flash === modelData.e ? Qt.alpha(root.theme.primary, 0.35)
                        : index === root.selected ? root.theme.secondary_container
                        : cellMouse.containsMouse ? Qt.alpha(root.theme.on_surface, 0.08) : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: modelData.e
                    font.family: root.emojiFont
                    font.pixelSize: 32
                }
                MouseArea {
                    id: cellMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onContainsMouseChanged: root.hovered = containsMouse ? index : (root.hovered === index ? -1 : root.hovered)
                    onClicked: (m) => root.pick(index, m.button === Qt.RightButton)
                }
            }

            Text {
                anchors.centerIn: parent
                visible: grid.count === 0
                text: root.all.length === 0 ? I18n.t("Loading…")
                    : root.group === -1 && root.query === "" ? I18n.t("Nothing used yet")
                    : I18n.t("No matches")
                color: root.theme.on_surface_variant
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(13)
            }
        }

        Item {
            id: footer
            width: parent.width
            height: 20
            readonly property int at: root.hovered >= 0 ? root.hovered : root.selected
            readonly property var cur: at < root.shown.length ? root.shown[at] : null

            Text {
                anchors.left: parent.left
                anchors.right: hint.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: root.copied ? I18n.t("Copied")
                    : footer.cur ? footer.cur.n
                    : (root.groups.find(g => g.id === root.group) || {}).name || ""
                color: root.theme.on_surface
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(12)
            }
            Text {
                id: hint
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.released ? I18n.t("Typing into your window · click search to search") : I18n.t("Enter types · Ctrl+Enter or right click copies")
                color: Qt.alpha(root.theme.on_surface_variant, 0.7)
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(11)
            }
        }
    }
}
