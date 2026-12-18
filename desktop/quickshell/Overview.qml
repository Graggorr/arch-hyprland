import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets

// The workspace overview on Super+Tab, after Windows' Task View. Every
// monitor gets its own full-screen layer showing the workspaces that monitor
// owns (n*10+1 .. n*10+10): the six named ones, any extra that holds windows,
// and one empty "new" tile. Each tile is a scaled copy of the monitor — its
// wallpaper with every window drawn live at its real place and size.
//
// Click a window to focus it, a tile to switch to that workspace, the ×
// on a window to close it; drag a window onto another tile to move it there.
// Keys work on the focused monitor: arrows pick a tile, Enter switches,
// 1-9/0 jump straight to a slot, Escape (or Super+Tab again) closes.
Scope {
    id: root

    property var themeFor: name => null
    property bool shown: false

    property var wallpapers: ({})
    property var names: ({})

    // Bumped whenever window geometry may have moved, so every tile re-reads
    // lastIpcObject (a snapshot, not a live binding).
    property int rev: 0

    function open() {
        Hyprland.refreshMonitors();
        Hyprland.refreshWorkspaces();
        Hyprland.refreshToplevels();
        root.rev++;
        root.shown = true;
    }
    function close() { root.shown = false; }
    function toggle() { if (root.shown) close(); else open(); }

    function dispatch(lua) { Hyprland.dispatch(lua); }
    function goWorkspace(id) {
        root.close();
        root.dispatch("hl.dsp.focus({ workspace = " + id + " })");
    }
    function focusWindow(addr) {
        root.close();
        root.dispatch('hl.dsp.focus({ window = "address:0x' + addr + '" })');
    }
    function closeWindow(addr) {
        root.dispatch('hl.dsp.window.close({ window = "address:0x' + addr + '" })');
        refreshSoon.restart();
    }
    function moveWindow(addr, ws) {
        root.dispatch('hl.dsp.window.move({ workspace = ' + ws + ', follow = false, window = "address:0x' + addr + '" })');
        refreshSoon.restart();
    }

    Timer {
        id: refreshSoon
        interval: 120
        onTriggered: { Hyprland.refreshToplevels(); Hyprland.refreshWorkspaces(); root.rev++; }
    }

    // Windows opening, closing or moving while the overview is up.
    Connections {
        target: Hyprland
        enabled: root.shown
        function onRawEvent(event) {
            const n = event.name;
            if (n === "openwindow" || n === "closewindow" || n === "movewindow" || n === "movewindowv2"
                    || n === "changefloatingmode" || n === "fullscreen")
                refreshSoon.restart();
        }
    }

    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { root.close(); }
    }

    FileView {
        path: "@HOME@/.config/hypr/wallpapers.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.wallpapers = JSON.parse(text()) || {}; } catch (e) { root.wallpapers = {}; } }
    }
    FileView {
        path: "@HOME@/.config/quickshell/workspace-names.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.names = JSON.parse(text()) || {}; } catch (e) { root.names = {}; } }
    }

    // Window class vs desktop entry with case and punctuation stripped, as the
    // dock does: Keeper's class is keeper-password-manager while its entry
    // says StartupWMClass=Keeper Password Manager.
    function norm(s) { return (s || "").toLowerCase().replace(/[^a-z0-9]/g, ""); }
    function entryByNorm(cls) {
        const k = root.norm(cls);
        const apps = DesktopEntries.applications.values;
        for (let i = 0; i < apps.length; i++) {
            const a = apps[i];
            if (root.norm(a.id) === k || root.norm(a.startupClass) === k || root.norm(a.name) === k) return a;
        }
        return null;
    }

    function iconFor(cls) {
        if (!cls) return Quickshell.iconPath("application-x-executable");
        const e = DesktopEntries.heuristicLookup(cls) || root.entryByNorm(cls);
        const name = e && e.icon ? e.icon : cls;
        if (name.startsWith("/")) return "file://" + name;
        const themed = Quickshell.iconPath(name, true) || Quickshell.iconPath(cls.toLowerCase(), true);
        if (themed) return themed;
        // Some apps (Keeper) ship their icon only in /usr/share/pixmaps,
        // which the icon theme lookup never searches.
        if (e && e.icon) return "file:///usr/share/pixmaps/" + name + ".png";
        return Quickshell.iconPath("application-x-executable");
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property var theme: root.themeFor(modelData.name)
            readonly property var pal: theme ? theme : fallback
            Theme { id: fallback }

            readonly property var hyprMon: Hyprland.monitorFor(modelData)
            readonly property bool focusedMon: Hyprland.focusedMonitor === hyprMon
            readonly property int activeWs: hyprMon && hyprMon.activeWorkspace ? hyprMon.activeWorkspace.id : -1
            readonly property int base: IslandState.screenRank(modelData.name) * 10

            // The tiles: slots 1-6 always, 7-10 when occupied, then one free
            // slot as the "new desktop" tile.
            readonly property var tiles: {
                root.rev;
                const occupied = {};
                const tops = Hyprland.toplevels.values;
                for (let i = 0; i < tops.length; i++)
                    if (tops[i].workspace) occupied[tops[i].workspace.id] = true;
                if (activeWs > 0) occupied[activeWs] = true;
                const out = [];
                let fresh = -1;
                for (let s = 1; s <= 10; s++) {
                    const id = base + s;
                    if (s <= 6 || occupied[id]) out.push({ id: id, slot: s, fresh: false });
                    else if (fresh < 0) fresh = id;
                }
                if (fresh > 0) out.push({ id: fresh, slot: fresh - base, fresh: true });
                return out;
            }

            property int sel: 0
            function selectActive() {
                for (let i = 0; i < tiles.length; i++) if (tiles[i].id === activeWs) { sel = i; return; }
                sel = 0;
            }

            visible: root.shown
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-overview"
            WlrLayershell.keyboardFocus: root.shown && focusedMon ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }

            onVisibleChanged: if (visible) { selectActive(); keys.forceActiveFocus(); }

            Rectangle {
                id: scrim
                anchors.fill: parent
                color: Qt.alpha(win.pal.surface_container_lowest, 0.72)
                opacity: root.shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 160 } }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.close()
                }
            }

            Item {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    const n = win.tiles.length;
                    const k = event.key;
                    if (k === Qt.Key_Escape) root.close();
                    else if (k === Qt.Key_Right || k === Qt.Key_Tab) win.sel = (win.sel + 1) % n;
                    else if (k === Qt.Key_Left || k === Qt.Key_Backtab) win.sel = (win.sel - 1 + n) % n;
                    else if (k === Qt.Key_Down) win.sel = Math.min(n - 1, win.sel + grid.cols);
                    else if (k === Qt.Key_Up) win.sel = Math.max(0, win.sel - grid.cols);
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space)
                        root.goWorkspace(win.tiles[win.sel].id);
                    else if (k >= Qt.Key_1 && k <= Qt.Key_9) root.goWorkspace(win.base + (k - Qt.Key_0));
                    else if (k === Qt.Key_0) root.goWorkspace(win.base + 10);
                    else return;
                    event.accepted = true;
                }
            }

            Text {
                id: heading
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 64
                text: I18n.t("Workspaces")
                color: win.pal.on_surface
                font.pixelSize: 22
                font.weight: Font.DemiBold
                opacity: 0.9
            }

            // Scaled-monitor tiles, as large as the screen allows.
            Item {
                id: grid
                anchors.top: heading.bottom
                anchors.topMargin: 36
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 110
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 80
                anchors.rightMargin: 80

                readonly property int n: win.tiles.length
                readonly property int cols: n <= 4 ? n : (n <= 6 ? 3 : 4)
                readonly property int rows: Math.ceil(n / Math.max(1, cols))
                readonly property real gap: 36
                readonly property real label: 34
                readonly property real aspect: win.modelData.width / Math.max(1, win.modelData.height)
                readonly property real tileW: Math.min((width - gap * (cols - 1)) / Math.max(1, cols),
                                                       ((height - gap * (rows - 1)) / Math.max(1, rows) - label) * aspect)
                readonly property real tileH: tileW / aspect

                Grid {
                    anchors.centerIn: parent
                    columns: grid.cols
                    columnSpacing: grid.gap
                    rowSpacing: grid.gap

                    Repeater {
                        model: win.tiles

                        Item {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property int wsId: modelData.id
                            readonly property bool current: wsId === win.activeWs
                            readonly property bool selected: index === win.sel && win.focusedMon
                            readonly property real k: grid.tileW / win.modelData.width
                            property bool dropHover: false

                            width: grid.tileW
                            height: grid.tileH + grid.label

                            // This workspace's windows, back to front.
                            readonly property var windows: {
                                root.rev;
                                const out = [];
                                const tops = Hyprland.toplevels.values;
                                for (let i = 0; i < tops.length; i++) {
                                    const t = tops[i];
                                    if (!t.workspace || t.workspace.id !== wsId) continue;
                                    const o = t.lastIpcObject;
                                    if (!o || !o.at || !o.size || o.hidden || o.mapped === false) continue;
                                    out.push({ tl: t, o: o });
                                }
                                out.sort((a, b) => {
                                    const fa = a.o.floating ? 1 : 0, fb = b.o.floating ? 1 : 0;
                                    if (fa !== fb) return fa - fb;
                                    return (b.o.focusHistoryID || 0) - (a.o.focusHistoryID || 0);
                                });
                                return out;
                            }

                            ClippingRectangle {
                                id: screenRect
                                width: grid.tileW
                                height: grid.tileH
                                radius: 14
                                color: win.pal.surface_container
                                scale: hover.containsMouse || tile.selected ? 1.025 : 1
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                Image {
                                    anchors.fill: parent
                                    readonly property var wp: root.wallpapers[win.modelData.name]
                                    source: wp && wp.path ? "file://" + wp.path : ""
                                    sourceSize.width: 640
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    opacity: tile.modelData.fresh ? 0.35 : 1
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: Qt.alpha(win.pal.surface, tile.windows.length ? 0.18 : 0.38)
                                }

                                MouseArea {
                                    id: hover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.goWorkspace(tile.wsId)
                                    onEntered: if (win.focusedMon) win.sel = tile.index
                                }

                                Text {
                                    visible: tile.modelData.fresh
                                    anchors.centerIn: parent
                                    text: "+"
                                    color: win.pal.on_surface
                                    font.pixelSize: grid.tileH * 0.35
                                    font.weight: Font.Light
                                    opacity: 0.85
                                }

                                Repeater {
                                    model: tile.windows

                                    Item {
                                        id: w
                                        required property var modelData
                                        readonly property var tl: modelData.tl
                                        readonly property var o: modelData.o
                                        readonly property string addr: tl.address

                                        readonly property real homeX: (o.at[0] - win.modelData.x) * tile.k
                                        readonly property real homeY: (o.at[1] - win.modelData.y) * tile.k
                                        x: homeX
                                        y: homeY
                                        width: Math.max(8, o.size[0] * tile.k)
                                        height: Math.max(8, o.size[1] * tile.k)

                                        Drag.active: ma.drag.active
                                        Drag.keys: ["overview-window"]
                                        Drag.hotSpot.x: width / 2
                                        Drag.hotSpot.y: height / 2
                                        property string dragAddr: addr

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 6
                                            color: win.pal.surface_container_high
                                            visible: !shot.hasContent
                                        }
                                        ScreencopyView {
                                            id: shot
                                            anchors.fill: parent
                                            captureSource: root.shown ? w.tl.wayland : null
                                            live: root.shown
                                            constraintSize: Qt.size(w.width * 2, w.height * 2)
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 6
                                            color: "transparent"
                                            border.width: ma.containsMouse ? 2 : 1
                                            border.color: ma.containsMouse ? win.pal.primary : Qt.alpha(win.pal.outline, 0.35)
                                        }

                                        IconImage {
                                            readonly property real sz: Math.min(36, Math.max(16, Math.min(w.width, w.height) * 0.28))
                                            implicitSize: sz
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: Math.min(10, w.height * 0.08)
                                            source: root.iconFor(w.o["class"] || w.o.initialClass)
                                        }

                                        MouseArea {
                                            id: ma
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            drag.target: w
                                            drag.threshold: 8
                                            onEntered: if (win.focusedMon) win.sel = tile.index
                                            onClicked: root.focusWindow(w.addr)
                                            onReleased: {
                                                if (!ma.drag.active) return;
                                                w.Drag.drop();
                                                w.x = Qt.binding(() => w.homeX);
                                                w.y = Qt.binding(() => w.homeY);
                                            }
                                        }
                                        states: State {
                                            when: ma.drag.active
                                            ParentChange { target: w; parent: dragLayer }
                                            PropertyChanges { target: w; z: 10; opacity: 0.85 }
                                        }

                                        // Close button.
                                        Rectangle {
                                            visible: ma.containsMouse || closeArea.containsMouse
                                            width: 22; height: 22; radius: 11
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 4
                                            color: closeArea.containsMouse ? win.pal.error : Qt.alpha(win.pal.surface, 0.85)
                                            Text {
                                                anchors.centerIn: parent
                                                text: "×"
                                                font.pixelSize: 16
                                                color: closeArea.containsMouse ? win.pal.on_error : win.pal.on_surface
                                            }
                                            MouseArea {
                                                id: closeArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: root.closeWindow(w.addr)
                                            }
                                        }
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    keys: ["overview-window"]
                                    onEntered: tile.dropHover = true
                                    onExited: tile.dropHover = false
                                    onDropped: drop => {
                                        tile.dropHover = false;
                                        const a = drop.source ? drop.source.dragAddr : "";
                                        if (a) root.moveWindow(a, tile.wsId);
                                    }
                                }
                            }

                            Rectangle {
                                anchors.fill: screenRect
                                scale: screenRect.scale
                                radius: screenRect.radius
                                color: "transparent"
                                border.width: tile.dropHover || tile.selected ? 3 : (tile.current ? 2 : 1)
                                border.color: tile.dropHover ? win.pal.tertiary
                                    : tile.selected ? win.pal.primary
                                    : tile.current ? Qt.alpha(win.pal.primary, 0.7)
                                    : Qt.alpha(win.pal.outline, 0.4)
                            }

                            Row {
                                anchors.top: screenRect.bottom
                                anchors.topMargin: 10
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 8
                                Rectangle {
                                    visible: tile.current
                                    width: 8; height: 8; radius: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: win.pal.primary
                                }
                                Text {
                                    text: tile.modelData.fresh ? I18n.t("New workspace")
                                        : (root.names[String(tile.wsId)] ? I18n.t(root.names[String(tile.wsId)]) : I18n.t("Workspace") + " " + tile.modelData.slot)
                                    color: tile.current || tile.selected ? win.pal.on_surface : win.pal.on_surface_variant
                                    font.pixelSize: 15
                                    font.weight: tile.current ? Font.DemiBold : Font.Normal
                                }
                                Text {
                                    visible: !tile.modelData.fresh && tile.modelData.slot <= 10
                                    text: String(tile.modelData.slot % 10)
                                    color: win.pal.outline
                                    font.pixelSize: 13
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                }
            }

            // Dragged windows are lifted here so they can travel across tiles.
            Item { id: dragLayer; anchors.fill: parent; z: 100 }
        }
    }
}
