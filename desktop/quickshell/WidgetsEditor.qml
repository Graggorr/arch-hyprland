import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets

// Settings → Widgets: the one place desktop widgets are placed, moved,
// resized and removed. A scaled picture of the chosen monitor, its wallpaper
// under it and the top bar and dock drawn in, with every widget on it as a
// box you drag. The desktop itself (DesktopWidgets.qml) never moves them.
Column {
    id: root

    property var theme
    spacing: 12

    // ── the catalogue ─────────────────────────────────────────────
    // The Control Center's controls (read from a hub that never shows),
    // then what only a desktop has. App shortcuts come from the app search.
    ControlCenter {
        id: catalog
        visible: false
        edit: true
        active: false
        single: ({ id: "", w: 1, h: 1 })
        width: 0; height: 0
        theme: root.theme
    }
    readonly property var own: [
        { id: "clock", name: I18n.t("Clock"),       glyph: "\u{f0150}", minW: 2, minH: 1, w: 4, h: 2 },
        { id: "sys",   name: I18n.t("System load"), glyph: "\u{f04c5}", minW: 2, minH: 1, w: 3, h: 2 }
    ]
    readonly property var defs: root.own.concat(catalog.defs.map(d => ({
        id: d.id, name: d.name, glyph: d.glyph,
        minW: d.minW || 1, minH: d.minH || 1, w: d.w, h: d.h })))
    function defOf(id) {
        if (id.indexOf("app:") === 0) {
            const e = DesktopEntries.heuristicLookup(id.slice(4));
            return { id: id, name: e ? e.name : id.slice(4), glyph: "\u{f003b}", minW: 1, minH: 1, w: 1, h: 1, icon: e ? e.icon : "" };
        }
        for (const d of root.defs) if (d.id === id) return d;
        return null;
    }

    // ── which monitor ─────────────────────────────────────────────
    property string screenName: Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
    readonly property var screenObj: {
        for (const s of Quickshell.screens) if (s.name === root.screenName) return s;
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }
    readonly property real sw: screenObj ? screenObj.width : 1920
    readonly property real sh: screenObj ? screenObj.height : 1080

    // ── which workspace ───────────────────────────────────────────
    // Each monitor owns ten workspaces (hyprland.lua's workspace rules), in
    // order of the monitors left to right. 0 = every workspace of it.
    readonly property int wsBase: {
        const xs = Quickshell.screens.map(s => s.x).sort((a, b) => a - b);
        return Math.max(0, xs.indexOf(root.screenObj ? root.screenObj.x : 0)) * 10;
    }
    function activeWsOf(name) {
        const m = Hyprland.monitors.values.find(m => m.name === name);
        return m && m.activeWorkspace ? m.activeWorkspace.id : 0;
    }
    property int wsSel: root.activeWsOf(root.screenName)
    function pickScreen(name) {
        root.screenName = name;
        root.wsSel = root.activeWsOf(name);
        root.selId = "";
    }
    FileView {
        id: wsNamesFile
        path: Quickshell.env("HOME") + "/.config/quickshell/workspace-names.json"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property var wsNames: {
        try { return JSON.parse(wsNamesFile.text() || "{}"); } catch (e) { return {}; }
    }

    readonly property var all: IslandState.cfg.desktopWidgets || []
    function onHere(w) { return w.screen === root.screenName && (w.ws || 0) === root.wsSel; }
    readonly property var mine: root.all.filter(w => root.onHere(w))
    // Shown greyed under a single workspace's own: what every workspace of
    // this monitor carries, so nothing is placed on top of it blind.
    readonly property var shared: root.wsSel === 0 ? []
        : root.all.filter(w => w.screen === root.screenName && !(w.ws || 0))
    property string selId: ""
    readonly property var sel: {
        for (const w of root.mine) if (w.id === root.selId) return w;
        return null;
    }

    readonly property real cellPx: IslandState.cfg.widgetCell
    readonly property real gapPx: 10
    function pxW(w) { return w * (root.cellPx + root.gapPx) - root.gapPx; }

    function commitMine(list) {
        IslandState.setDesktopWidgets(root.all.filter(w => !root.onHere(w)).concat(list));
    }
    function update(id, patch) {
        root.commitMine(root.mine.map(w => w.id === id ? Object.assign({}, w, patch) : w));
    }
    function remove(id) {
        root.commitMine(root.mine.filter(w => w.id !== id));
        if (root.selId === id) root.selId = "";
    }
    // A new widget lands in the first spot clear of the others, scanning
    // from the top-left below the bar.
    function add(id) {
        const d = root.defOf(id);
        if (!d || root.mine.some(w => w.id === id)) { root.selId = id; return; }
        const W = root.pxW(d.w), H = root.pxW(d.h);
        const top = IslandState.barBand + 24;
        let at = null;
        for (let y = top; !at && y + H < root.sh - 80; y += 40)
            for (let x = 40; x + W < root.sw - 40; x += 40) {
                const hit = root.mine.some(o => {
                    const ox = o.x * root.sw, oy = o.y * root.sh;
                    return x < ox + root.pxW(o.w) + 16 && ox < x + W + 16 && y < oy + root.pxW(o.h) + 16 && oy < y + H + 16;
                });
                if (!hit) { at = { x: x, y: y }; break; }
            }
        if (!at) at = { x: 40, y: top };
        root.commitMine(root.mine.concat([{ id: id, screen: root.screenName, ws: root.wsSel,
            x: at.x / root.sw, y: at.y / root.sh, w: d.w, h: d.h }]));
        root.selId = id;
    }
    function resize(dw, dh) {
        const s = root.sel;
        if (!s) return;
        const d = root.defOf(s.id) || { minW: 1, minH: 1 };
        const w = Math.max(d.minW, Math.min(12, s.w + dw));
        const h = Math.max(d.minH, Math.min(12, s.h + dh));
        // keep it on screen as it grows
        const x = Math.min(s.x, Math.max(0, (root.sw - root.pxW(w)) / root.sw));
        const y = Math.min(s.y, Math.max(0, (root.sh - root.pxW(h)) / root.sh));
        root.update(s.id, { w: w, h: h, x: x, y: y });
    }

    // ── monitor chips ─────────────────────────────────────────────
    Row {
        spacing: 6
        visible: Quickshell.screens.length > 1
        Repeater {
            model: Quickshell.screens
            Rectangle {
                id: monChip
                required property var modelData
                readonly property bool on: modelData.name === root.screenName
                width: monText.implicitWidth + 22
                height: 28; radius: 9
                color: on ? root.theme.secondary_container
                     : monHov.hovered ? Qt.alpha(root.theme.on_surface, 0.10) : Qt.alpha(root.theme.on_surface, 0.05)
                Behavior on color { ColorAnimation { duration: 120 } }
                Text {
                    id: monText
                    anchors.centerIn: parent
                    text: "\u{f0379}  " + monChip.modelData.name
                    color: monChip.on ? root.theme.on_secondary_container : root.theme.on_surface
                    font.family: root.theme.fontMono
                    font.pixelSize: 11
                }
                HoverHandler { id: monHov; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.pickScreen(monChip.modelData.name)
                }
            }
        }
    }

    // ── workspace chips ───────────────────────────────────────────
    Flow {
        width: root.width
        spacing: 5
        Repeater {
            model: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
            Rectangle {
                id: wsChip
                required property int modelData
                readonly property int wsId: modelData === 0 ? 0 : root.wsBase + modelData
                readonly property bool on: root.wsSel === wsId
                readonly property int count: root.all.filter(w => w.screen === root.screenName && (w.ws || 0) === wsChip.wsId).length
                readonly property string label: modelData === 0 ? I18n.t("Every workspace")
                    : (modelData % 10) + (root.wsNames[String(wsId)] ? " · " + root.wsNames[String(wsId)] : "")
                width: wsText.implicitWidth + 18
                height: 26; radius: 9
                color: on ? root.theme.secondary_container
                     : wsHov.hovered ? Qt.alpha(root.theme.on_surface, 0.10) : Qt.alpha(root.theme.on_surface, 0.05)
                Behavior on color { ColorAnimation { duration: 120 } }
                Text {
                    id: wsText
                    anchors.centerIn: parent
                    text: wsChip.label + (wsChip.count > 0 ? "  " + wsChip.count : "")
                    color: wsChip.on ? root.theme.on_secondary_container : root.theme.on_surface
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(10)
                }
                HoverHandler { id: wsHov; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent
                    onClicked: { root.wsSel = wsChip.wsId; root.selId = ""; }
                }
            }
        }
    }

    // ── the monitor in miniature ──────────────────────────────────
    FileView {
        id: wpFile
        path: Quickshell.env("HOME") + "/.config/hypr/wallpapers.json"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property string wallpaper: {
        try {
            const j = JSON.parse(wpFile.text() || "{}")[root.screenName];
            return j && j.kind === "image" && j.path ? "file://" + j.path : "";
        } catch (e) { return ""; }
    }

    Rectangle {
        id: stage
        width: root.width
        height: width * root.sh / root.sw
        radius: 12
        clip: true
        color: root.theme.surface_container_low
        border.width: 1
        border.color: Qt.alpha(root.theme.outline_variant, 0.8)
        readonly property real k: width / root.sw

        Image {
            anchors.fill: parent
            source: root.wallpaper
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 900
            asynchronous: true
            opacity: 0.85
        }
        // the top bar and the dock, so nothing is placed under them blind
        Rectangle {
            width: parent.width
            height: IslandState.barBand * stage.k
            color: Qt.alpha(root.theme.surface_container, 0.85)
        }
        Rectangle {
            visible: IslandState.cfg.dock
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6 * stage.k
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.3
            height: 58 * stage.k
            radius: 14 * stage.k
            color: Qt.alpha(root.theme.surface_container, 0.85)
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.selId = ""
        }

        Repeater {
            model: root.shared
            Rectangle {
                required property var modelData
                width: root.pxW(modelData.w) * stage.k
                height: root.pxW(modelData.h) * stage.k
                x: modelData.x * stage.width
                y: modelData.y * stage.height
                radius: 20 * stage.k + 2
                color: Qt.alpha(root.theme.surface_container, 0.35)
                border.width: 1
                border.color: Qt.alpha(root.theme.fg, 0.15)
                Text {
                    anchors.centerIn: parent
                    text: (root.defOf(parent.modelData.id) || { glyph: "?" }).glyph
                    color: Qt.alpha(root.theme.fg, 0.4)
                    font.family: root.theme.fontMono
                    font.pixelSize: Math.max(9, Math.min(parent.height * 0.35, 16))
                }
            }
        }

        Repeater {
            model: root.mine

            Rectangle {
                id: box
                required property var modelData
                readonly property var def: root.defOf(modelData.id)
                readonly property bool on: root.selId === modelData.id
                width: root.pxW(modelData.w) * stage.k
                height: root.pxW(modelData.h) * stage.k
                x: modelData.x * stage.width
                y: modelData.y * stage.height
                radius: 20 * stage.k + 2
                color: Qt.alpha(root.theme.surface_container, on ? 0.9 : 0.75)
                border.width: on ? 2 : 1
                border.color: on ? root.theme.primary : Qt.alpha(root.theme.fg, 0.25)
                z: boxDrag.drag.active ? 10 : on ? 5 : 1

                Column {
                    anchors.centerIn: parent
                    width: parent.width - 6
                    spacing: 1
                    IconImage {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !!(box.def && box.def.icon)
                        implicitSize: Math.min(box.width, box.height) * 0.5
                        source: box.def && box.def.icon ? Quickshell.iconPath(box.def.icon, "application-x-executable") : ""
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !(box.def && box.def.icon)
                        text: box.def ? box.def.glyph : "?"
                        color: root.theme.primary
                        font.family: root.theme.fontMono
                        font.pixelSize: Math.max(10, Math.min(box.height * 0.4, 20))
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        visible: box.height > 34 && box.width > 44
                        elide: Text.ElideRight
                        text: box.def ? box.def.name : box.modelData.id
                        color: root.theme.fg
                        font.family: root.theme.fontSans
                        font.pixelSize: 9
                    }
                }

                MouseArea {
                    id: boxDrag
                    anchors.fill: parent
                    cursorShape: boxDrag.drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    drag.target: box
                    drag.minimumX: 0
                    drag.minimumY: 0
                    drag.maximumX: stage.width - box.width
                    drag.maximumY: stage.height - box.height
                    drag.threshold: 2
                    onPressed: root.selId = box.modelData.id
                    onReleased: {
                        if (!boxDrag.drag.active && box.x === box.modelData.x * stage.width) return;
                        // snap to 10 real pixels so rows line up
                        const rx = Math.round(box.x / stage.k / 10) * 10;
                        const ry = Math.round(box.y / stage.k / 10) * 10;
                        root.update(box.modelData.id, { x: rx / root.sw, y: ry / root.sh });
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: root.mine.length === 0
            text: root.wsSel === 0 ? I18n.t("Nothing on every workspace yet — add a widget below")
                                    : I18n.t("No widgets on this workspace yet — add one below")
            color: root.theme.fg
            style: Text.Outline
            styleColor: Qt.alpha("black", 0.5)
            font.family: root.theme.fontSans
            font.pixelSize: IslandState.ts(12)
        }
    }

    // ── the selected widget ───────────────────────────────────────
    Flow {
        width: root.width
        spacing: 5
        visible: root.sel !== null

        Text {
            height: 26
            verticalAlignment: Text.AlignVCenter
            rightPadding: 8
            text: root.sel ? (root.defOf(root.sel.id) || { name: root.sel.id }).name + " · " + root.sel.w + "\u{00d7}" + root.sel.h : ""
            color: root.theme.fg
            font.family: root.theme.fontSans
            font.pixelSize: IslandState.ts(11)
            font.weight: Font.DemiBold
        }
        Repeater {
            model: [
                { label: I18n.t("Narrower"), glyph: "\u{f0374}", dw: -1, dh: 0 },
                { label: I18n.t("Wider"),    glyph: "\u{f0415}", dw: 1,  dh: 0 },
                { label: I18n.t("Shorter"),  glyph: "\u{f0374}", dw: 0,  dh: -1 },
                { label: I18n.t("Taller"),   glyph: "\u{f0415}", dw: 0,  dh: 1 },
                { label: I18n.t("Remove"),   glyph: "\u{f0156}", rm: true }
            ]
            Rectangle {
                id: act
                required property var modelData
                width: actRow.implicitWidth + 18
                height: 26; radius: 9
                color: modelData.rm
                    ? (actHov.hovered ? root.theme.error_container : Qt.alpha(root.theme.error, 0.12))
                    : (actHov.hovered ? Qt.alpha(root.theme.on_surface, 0.10) : Qt.alpha(root.theme.on_surface, 0.05))
                Behavior on color { ColorAnimation { duration: 120 } }
                Row {
                    id: actRow
                    anchors.centerIn: parent
                    spacing: 5
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: act.modelData.glyph
                        color: act.modelData.rm ? root.theme.error : Qt.alpha(root.theme.on_surface, 0.9)
                        font.family: root.theme.fontMono
                        font.pixelSize: 11
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: act.modelData.label
                        color: act.modelData.rm ? root.theme.error : root.theme.on_surface
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(10)
                    }
                }
                HoverHandler { id: actHov; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent
                    onClicked: act.modelData.rm ? root.remove(root.selId) : root.resize(act.modelData.dw, act.modelData.dh)
                }
            }
        }
    }

    // ── add ───────────────────────────────────────────────────────
    component AddChip: Rectangle {
        id: chip
        property string wid: ""
        property string glyph: ""
        property string icon: ""
        property string label: ""
        width: chipRow.implicitWidth + 18
        height: 26; radius: 9
        color: chipHov.hovered ? Qt.alpha(root.theme.on_surface, 0.10) : Qt.alpha(root.theme.on_surface, 0.05)
        Behavior on color { ColorAnimation { duration: 120 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 5
            IconImage {
                anchors.verticalCenter: parent.verticalCenter
                visible: chip.icon !== ""
                implicitSize: 14
                source: chip.icon !== "" ? Quickshell.iconPath(chip.icon, "application-x-executable") : ""
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: chip.icon === ""
                text: chip.glyph
                color: Qt.alpha(root.theme.on_surface, 0.9)
                font.family: root.theme.fontMono
                font.pixelSize: 11
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.label
                color: root.theme.on_surface
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(10)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0415}"
                color: Qt.alpha(root.theme.on_surface_variant, 0.7)
                font.family: root.theme.fontMono
                font.pixelSize: 10
            }
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            anchors.fill: parent
            onClicked: root.add(chip.wid)
        }
    }

    Text {
        text: I18n.t("Add a widget")
        color: Qt.alpha(root.theme.on_surface_variant, 0.9)
        font.family: root.theme.fontSans
        font.pixelSize: IslandState.ts(11)
        font.weight: Font.DemiBold
    }
    Flow {
        width: root.width
        spacing: 5
        Repeater {
            model: root.defs.filter(d => !root.mine.some(w => w.id === d.id))
            AddChip {
                required property var modelData
                wid: modelData.id
                glyph: modelData.glyph
                label: modelData.name
            }
        }
    }

    Text {
        text: I18n.t("Add an app shortcut")
        color: Qt.alpha(root.theme.on_surface_variant, 0.9)
        font.family: root.theme.fontSans
        font.pixelSize: IslandState.ts(11)
        font.weight: Font.DemiBold
    }
    Rectangle {
        width: Math.min(root.width, 320)
        height: 30; radius: 9
        color: Qt.alpha(root.theme.on_surface, 0.05)
        border.width: appQuery.activeFocus ? 1 : 0
        border.color: Qt.alpha(root.theme.primary, 0.6)
        TextInput {
            id: appQuery
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: root.theme.fg
            font.family: root.theme.fontSans
            font.pixelSize: IslandState.ts(11)
            clip: true
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: appQuery.text === ""
                text: I18n.t("Search apps…")
                color: Qt.alpha(root.theme.on_surface_variant, 0.6)
                font: appQuery.font
            }
        }
    }
    Flow {
        width: root.width
        spacing: 5
        visible: appQuery.text.trim() !== ""
        Repeater {
            model: {
                const q = appQuery.text.trim().toLowerCase();
                if (!q) return [];
                return DesktopEntries.applications.values
                    .filter(e => !e.noDisplay && (e.name || "").toLowerCase().indexOf(q) >= 0)
                    .slice(0, 12);
            }
            AddChip {
                required property var modelData
                wid: "app:" + modelData.id
                icon: modelData.icon || ""
                label: modelData.name
            }
        }
    }

    Text {
        width: root.width
        wrapMode: Text.WordWrap
        text: I18n.t("Widgets sit on the desktop under every window, each on its workspace or on every workspace of its monitor · drag a box here, or hold Super and drag the widget itself on the desktop · pick one to resize or remove it")
        color: Qt.alpha(root.theme.on_surface_variant, 0.55)
        font.family: root.theme.fontMono
        font.pixelSize: 9
    }
}
