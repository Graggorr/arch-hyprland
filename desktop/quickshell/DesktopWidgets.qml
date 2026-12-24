import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets

// Widgets on the desktop: one layer surface per monitor on the bottom layer,
// above the wallpaper and under every window, so they are part of the
// desktop rather than windows of their own — no focus, no tiling, no
// workspace, never in front of an app. Each belongs to one workspace (ws, the
// Hyprland id) or to every workspace of its monitor (ws 0), and shows only
// while that workspace is up. They are placed in Settings → Widgets
// (WidgetsEditor.qml); on the desktop, Super held + a left drag moves one.
//
// The widgets are the Control Center's controls, each drawn alone by a
// ControlCenter in single mode, plus a few that only make sense on a desktop:
// a large clock, system load and app shortcuts.
PanelWindow {
    id: root

    property var theme
    property string screenName: screen ? screen.name : ""

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "quickshell-widgets"
    // Notes takes typing, so a click on a widget may take the keyboard;
    // nothing else on this layer ever asks for it.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    visible: IslandState.cfg.widgetsOn && root.placed.length > 0

    // The monitor's size, not this window's: the window's own size follows
    // `visible`, which follows `placed`.
    readonly property real sw: screen ? screen.width : 0
    readonly property real sh: screen ? screen.height : 0
    readonly property real gap: 10
    readonly property real pitch: IslandState.cfg.widgetCell + root.gap

    // Desktop-only kinds; everything else is a Control Center id.
    readonly property var ownKinds: ["clock", "sys"]
    function kindOf(id) {
        if (id.indexOf("app:") === 0) return "app";
        return root.ownKinds.indexOf(id) >= 0 ? id : "cc";
    }

    readonly property var hmon: root.screen ? Hyprland.monitorFor(root.screen) : null
    readonly property int activeWs: root.hmon && root.hmon.activeWorkspace ? root.hmon.activeWorkspace.id : -1
    readonly property bool moving: IslandState.superHeld

    readonly property var placed: {
        const all = IslandState.cfg.desktopWidgets || [];
        const out = [];
        for (const w of all) {
            if (w.screen !== root.screenName) continue;
            if (w.ws && w.ws !== root.activeWs) continue;
            const pw = w.w * root.pitch - root.gap, ph = w.h * root.pitch - root.gap;
            out.push({ id: w.id, ws: w.ws || 0, w: w.w, h: w.h, kind: root.kindOf(w.id),
                       px: Math.round(Math.max(0, Math.min(root.sw - pw, w.x * root.sw))),
                       py: Math.round(Math.max(0, Math.min(root.sh - ph, w.y * root.sh))),
                       pw: pw, ph: ph });
        }
        return out;
    }

    // The widget the pointer is on. A changed list rebuilds every widget,
    // and one that vanishes under the pointer (a workspace switch) never
    // reports leaving, so a rebuild starts from none.
    property string hoverId: ""
    onPlacedChanged: root.hoverId = ""
    onHoverIdChanged: IslandState.widgetHover(root.screenName, root.hoverId !== "")
    Component.onDestruction: IslandState.widgetHover(root.screenName, false)

    // Input only where a widget is; the rest of the screen stays the desktop.
    mask: Region { regions: maskParts.instances }
    Variants {
        id: maskParts
        model: root.placed
        Region {
            required property var modelData
            x: modelData.px; y: modelData.py
            width: modelData.pw; height: modelData.ph
        }
    }

    Repeater {
        model: root.placed

        Item {
            id: wgt
            required property var modelData
            x: modelData.px
            y: modelData.py
            width: modelData.pw
            height: modelData.ph

            z: mover.pressed ? 10 : 0
            scale: mover.pressed ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.fill: parent
                radius: 20
                color: Qt.alpha(root.theme.surface_container, IslandState.cfg.widgetOpacity)
                border.width: root.moving ? 2 : 1
                border.color: root.moving ? Qt.alpha(root.theme.primary, 0.8) : Qt.alpha(root.theme.fg, 0.08)
            }

            // A widget built under a resting pointer is handed a hover from
            // Qt's last known position, even when a window now covers it (a
            // workspace switch). Only real motion counts: the first position
            // a hover starts with is that made-up one.
            HoverHandler {
                property int moves: 0
                readonly property point pos: point.position
                onHoveredChanged: {
                    moves = 0;
                    if (!hovered && root.hoverId === wgt.modelData.id) root.hoverId = "";
                }
                onPosChanged: if (hovered && ++moves >= 2) root.hoverId = wgt.modelData.id
            }

            Loader {
                anchors.fill: parent
                sourceComponent: wgt.modelData.kind === "clock" ? cClock
                    : wgt.modelData.kind === "sys" ? cSys
                    : wgt.modelData.kind === "app" ? cApp : cCc
                onLoaded: item.wi = wgt.modelData
            }

            // Super held: the widget is a thing you move, not a thing that
            // acts. Kept enabled through a drag Super is let go of halfway.
            MouseArea {
                id: mover
                anchors.fill: parent
                z: 20
                enabled: root.moving || pressed
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                drag.target: wgt
                drag.threshold: 2
                drag.minimumX: 0
                drag.minimumY: 0
                drag.maximumX: root.sw - wgt.width
                drag.maximumY: root.sh - wgt.height
                onReleased: {
                    const rx = Math.round(wgt.x / 10) * 10, ry = Math.round(wgt.y / 10) * 10;
                    const list = (IslandState.cfg.desktopWidgets || []).map(w =>
                        w.id === wgt.modelData.id && w.screen === root.screenName && (w.ws || 0) === wgt.modelData.ws
                            ? Object.assign({}, w, { x: rx / root.sw, y: ry / root.sh }) : w);
                    IslandState.setDesktopWidgets(list);
                }
            }
        }
    }

    Component {
        id: cCc
        ControlCenter {
            property var wi
            theme: root.theme
            active: root.visible
            single: wi
        }
    }

    // ── clock ─────────────────────────────────────────────────────
    Component {
        id: cClock
        Item {
            id: ck
            property var wi
            readonly property bool roomy: height >= 120
            SystemClock { id: clk; precision: SystemClock.Seconds }
            Column {
                anchors.centerIn: parent
                spacing: ck.roomy ? 4 : 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(clk.date, IslandState.cfg.clock24h ? "HH:mm" : "h:mm")
                    color: root.theme.fg
                    font.family: root.theme.fontClock
                    font.features: root.theme.clockFeatures
                    font.weight: Font.Black
                    font.pixelSize: Math.max(18, Math.min(ck.height * (ck.roomy ? 0.48 : 0.62), ck.width * 0.30))
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: ck.height >= 70
                    text: I18n.date(clk.date, ck.width >= 220 ? "dddd, d MMMM" : "ddd d MMM")
                    color: root.theme.primary
                    font.family: root.theme.fontSans
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.max(11, Math.min(ck.height * 0.12, 22))
                }
            }
        }
    }

    // ── system load: CPU, RAM and GPU as rings ────────────────────
    Component {
        id: cSys
        Item {
            id: sy
            property var wi
            readonly property var rows: [
                { label: "CPU", v: IslandState.cpuLoad },
                { label: "RAM", v: IslandState.memLoad },
                { label: "GPU", v: IslandState.gpuLoad }
            ]
            readonly property real ring: Math.min(sy.height - 34, (sy.width - 24) / 3 - 10)
            Row {
                anchors.centerIn: parent
                spacing: 10
                Repeater {
                    model: sy.rows
                    Column {
                        required property var modelData
                        spacing: 4
                        Item {
                            width: Math.max(28, sy.ring); height: width
                            RingProgress {
                                anchors.fill: parent
                                progress: Math.max(0, modelData.v)
                                ring: modelData.v > 0.85 ? root.theme.warn : root.theme.primary
                                track: root.theme.fg
                                thickness: Math.max(3, parent.width * 0.08)
                            }
                            Text {
                                anchors.centerIn: parent
                                text: modelData.v < 0 ? "–" : Math.round(modelData.v * 100)
                                color: root.theme.fg
                                font.family: root.theme.fontMono
                                font.pixelSize: Math.max(10, parent.width * 0.26)
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.label
                            color: Qt.alpha(root.theme.fg, 0.7)
                            font.family: root.theme.fontMono
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }
    }

    // ── app shortcut ──────────────────────────────────────────────
    Component {
        id: cApp
        Item {
            id: ap
            property var wi
            readonly property var entry: wi ? DesktopEntries.heuristicLookup(wi.id.slice(4)) : null
            Rectangle {
                anchors.fill: parent
                radius: 20
                color: apHov.hovered ? Qt.alpha(root.theme.fg, 0.10) : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Column {
                anchors.centerIn: parent
                spacing: 6
                IconImage {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: Math.max(24, Math.min(ap.width, ap.height) * (ap.height >= 110 ? 0.5 : 0.56))
                    source: ap.entry ? Quickshell.iconPath(ap.entry.icon, "application-x-executable")
                                     : Quickshell.iconPath("application-x-executable")
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: ap.height >= 100 || ap.width >= 160
                    width: Math.min(implicitWidth, ap.width - 16)
                    elide: Text.ElideRight
                    text: ap.entry ? ap.entry.name : ap.wi.id.slice(4)
                    color: root.theme.fg
                    font.family: root.theme.fontSans
                    font.pixelSize: 12
                }
            }
            HoverHandler { id: apHov; cursorShape: Qt.PointingHandCursor }
            MouseArea {
                anchors.fill: parent
                onClicked: if (ap.entry) ap.entry.execute()
            }
        }
    }
}
