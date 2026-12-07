import QtQuick
import QtQuick.Window
import QtQuick.Effects

// SDDM greeter styled after the Quickshell lock screen (LockContent.qml):
// the same graded glass wallpaper, accent wash and vignette, the big clock,
// and the island pill at the top edge acting as the password field. The
// leftmost display carries the password, the others show the ambient clock.
// Live data (wallpapers, palette, glass preset, clock prefs) is written into
// IslandData.qml by ~/.local/bin/sddm-theme-sync; the greeter cannot read $HOME.
Rectangle {
    id: root
    width: 2560
    height: 1440
    color: "black"

    IslandData { id: st }
    readonly property bool uk: st.data.language === "uk"
    readonly property var loc: Qt.locale(root.uk ? "uk_UA" : "en_US")
    readonly property var ukText: ({
        "Incorrect password": "Неправильний пароль",
        "Checking…": "Перевірка…",
        "Password": "Пароль",
        "password on the main display": "пароль на головному дисплеї"
    })
    function t(s) { return root.uk && root.ukText[s] ? root.ukText[s] : s; }

    readonly property var cfg: st.data
    // Each entry of cfg.screens is one monitor from ~/.config/hypr/monitors.json,
    // left to right as the desktop places them. A screen finds its entry by
    // model and serial (X11 and Wayland name connectors differently), then by
    // connector name, and only then by its own left-to-right position.
    readonly property int rank: {
        const list = cfg.screens;
        for (let i = 0; i < list.length; i++)
            if (list[i].model && list[i].model === Screen.model
                    && (!list[i].serial || list[i].serial === Screen.serialNumber))
                return i;
        const same = [];
        for (let i = 0; i < list.length; i++)
            if (list[i].model && list[i].model === Screen.model)
                same.push(i);
        if (same.length === 1)
            return same[0];
        for (let i = 0; i < list.length; i++)
            if (list[i].name && list[i].name === Screen.name)
                return i;
        let n = 0;
        const all = Qt.application.screens;
        for (let i = 0; i < all.length; i++)
            if (all[i].virtualX < Screen.virtualX) n++;
        return n;
    }
    readonly property bool primary: rank === 0
    readonly property var scr: cfg.screens[Math.min(rank, cfg.screens.length - 1)]
    readonly property var pal: scr.pal
    readonly property var gl: cfg.glass
    readonly property string fontMono: "JetBrainsMono Nerd Font"
    readonly property string fontSans: cfg.fontSans
    readonly property string fontClock: cfg.clockMono ? fontMono : cfg.fontDisplay

    property string user: userModel.lastUser
    property string realName: ""
    property int session: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property string sessionName: ""
    property string err: ""
    property bool busy: false

    property date now: new Date()
    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    function hours(d) {
        if (cfg.clock24h) return ("0" + d.getHours()).slice(-2);
        const h = d.getHours() % 12;
        return ("0" + (h === 0 ? 12 : h)).slice(-2);
    }

    readonly property string layout: {
        const l = keyboard.layouts[keyboard.currentLayout];
        return l ? String(l.shortName).toUpperCase() : "";
    }
    readonly property bool layoutEnglish: layout === "" || layout === "US" || layout === "EN"

    Repeater {
        model: userModel
        Item {
            required property int index
            required property string name
            required property string realName
            Component.onCompleted: {
                if (root.user === "" && index === 0) root.user = name;
                if (name === root.user) root.realName = realName;
            }
        }
    }

    Repeater {
        id: sessions
        model: sessionModel
        Item {
            required property int index
            required property string name
            readonly property string label: name
        }
    }
    function refreshSessionName() {
        const it = sessions.itemAt(root.session);
        root.sessionName = it ? it.label : "";
    }
    onSessionChanged: refreshSessionName()
    Component.onCompleted: {
        refreshSessionName();
        if (primary) input.forceActiveFocus();
    }

    function submit() {
        if (busy || input.text === "" || user === "") return;
        err = "";
        busy = true;
        sddm.login(user, input.text, session);
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false;
            root.err = root.t("Incorrect password");
            input.text = "";
            shake.restart();
            input.forceActiveFocus();
        }
    }

    // ── background ───────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.pal.surface_container }
            GradientStop { position: 0.55; color: root.pal.surface }
            GradientStop { position: 1.0; color: Qt.darker(root.pal.surface_container_lowest, 1.4) }
        }
    }

    Image {
        id: bg
        anchors.fill: parent
        source: root.scr.bg !== "" ? Qt.resolvedUrl("assets/" + root.scr.bg) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: false
        layer.enabled: true
    }

    MultiEffect {
        id: bgGraded
        anchors.fill: parent
        source: bg
        blurEnabled: true
        blur: root.gl.blur
        blurMax: 64
        brightness: root.gl.brightness
        contrast: root.gl.contrast
        saturation: root.gl.saturation
        visible: false
        layer.enabled: true
    }

    ShaderEffect {
        anchors.fill: parent
        property var source: bgGraded
        property real refraction: root.gl.refraction
        property real aberration: root.gl.aberration
        property real fresnel: root.gl.fresnel
        property real specular: root.gl.specular
        property real edge: root.gl.edge
        property real lens: root.gl.lens
        fragmentShader: Qt.resolvedUrl("glass.frag.qsb")
        visible: bg.status === Image.Ready
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.gl.dim * 0.5
        visible: bg.status === Image.Ready
    }

    Rectangle {
        anchors.fill: parent
        rotation: 20
        scale: 1.7
        opacity: 0.55
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(root.pal.accent, 0.55) }
            GradientStop { position: 0.45; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(root.pal.accent2, 0.40) }
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.30) }
            GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.10) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: if (root.primary) input.forceActiveFocus()
    }

    // ═══ PRIMARY: clock + date ═══════════════════════════════════
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -80
        visible: root.primary

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12

            Text {
                id: bigClock
                text: root.hours(root.now) + ":" + ("0" + root.now.getMinutes()).slice(-2)
                color: "white"
                font.family: root.fontClock
                font.pixelSize: 104
                font.weight: Font.Light
            }
            Text {
                anchors.baseline: bigClock.baseline
                visible: !root.cfg.clock24h
                text: root.now.getHours() < 12 ? "AM" : "PM"
                color: Qt.rgba(1, 1, 1, 0.6)
                font.family: root.fontClock
                font.pixelSize: 34
                font.weight: Font.Light
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.loc.toString(root.now, "dddd, d MMMM")
            color: Qt.rgba(1, 1, 1, 0.72)
            font.family: root.fontSans
            font.pixelSize: 17
        }
    }

    Text {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 36
        visible: root.primary
        text: root.realName !== "" ? root.realName : root.user
        color: Qt.rgba(1, 1, 1, 0.45)
        font.family: root.fontSans
        font.pixelSize: 12
    }

    // ═══ SECONDARY: ambient clock ═════════════════════════════════
    Item {
        anchors.fill: parent
        visible: !root.primary

        Column {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 96
            anchors.topMargin: 84
            spacing: -22

            Text {
                text: root.hours(root.now)
                color: Qt.rgba(1, 1, 1, 0.92)
                font.family: root.fontClock
                font.pixelSize: 180
                font.weight: Font.Thin
            }
            Row {
                spacing: 14
                Text {
                    id: ambMm
                    text: ("0" + root.now.getMinutes()).slice(-2)
                    color: Qt.alpha(root.pal.accent, 0.85)
                    font.family: root.fontClock
                    font.pixelSize: 180
                    font.weight: Font.Thin
                }
                Text {
                    anchors.baseline: ambMm.baseline
                    visible: !root.cfg.clock24h
                    text: root.now.getHours() < 12 ? "AM" : "PM"
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font.family: root.fontClock
                    font.pixelSize: 44
                    font.weight: Font.Thin
                }
            }
            Text {
                topPadding: 34
                text: root.loc.toString(root.now, "dddd, d MMMM").toUpperCase()
                color: Qt.rgba(1, 1, 1, 0.55)
                font.family: root.fontSans
                font.pixelSize: 15
                font.letterSpacing: 5
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40
            text: "\u{f033e}  " + root.t("password on the main display")
            color: Qt.rgba(1, 1, 1, 0.30)
            font.family: root.fontSans
            font.pixelSize: 11
            font.letterSpacing: 1
        }
    }

    // ── menu bar band ────────────────────────────────────────────
    Item {
        id: bar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.cfg.barHeight
        visible: root.cfg.menuBar

        component BarText: Text {
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            color: Qt.rgba(1, 1, 1, 0.85)
            font.family: root.fontSans
            font.pixelSize: 12
        }

        component BarButton: Text {
            id: bb
            signal clicked()
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            color: ma.containsMouse ? root.pal.accent : Qt.rgba(1, 1, 1, 0.85)
            font.family: root.fontMono
            font.pixelSize: 15
            MouseArea {
                id: ma
                anchors.fill: parent
                anchors.margins: -6
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bb.clicked()
            }
        }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 18

            BarText {
                text: "\u{f08c7}"
                font.family: root.fontMono
                font.pixelSize: 15
            }
            BarText {
                text: root.sessionName
                color: sessMa.containsMouse ? root.pal.accent : Qt.rgba(1, 1, 1, 0.85)
                visible: root.primary && sessionModel.rowCount() > 0
                MouseArea {
                    id: sessMa
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.session = (root.session + 1) % sessionModel.rowCount()
                }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 18

            BarText {
                text: root.layout
                visible: root.layout !== ""
                font.family: root.fontMono
                font.pixelSize: 10
            }
            BarButton {
                text: "\u{f04b2}"
                visible: sddm.canSuspend
                onClicked: sddm.suspend()
            }
            BarButton {
                text: "\u{f0709}"
                visible: sddm.canReboot
                onClicked: sddm.reboot()
            }
            BarButton {
                text: "\u{f0425}"
                visible: sddm.canPowerOff
                onClicked: sddm.powerOff()
            }
            BarText { text: root.loc.toString(root.now, "ddd d MMM") }
            BarText {
                text: root.hours(root.now).replace(/^0/, "") + ":"
                      + ("0" + root.now.getMinutes()).slice(-2)
                      + (root.cfg.clock24h ? "" : (root.now.getHours() < 12 ? " AM" : " PM"))
            }
        }
    }

    // ── the island pill: clock on secondaries, password on primary ─
    Rectangle {
        id: pill
        readonly property bool expanded: root.primary
            && (input.text !== "" || root.busy || root.err !== "")
        readonly property real padH: expanded ? 36 : 30
        property real shakeX: 0

        anchors.top: parent.top
        anchors.topMargin: root.cfg.edgeGap
        x: (parent.width - width) / 2 + shakeX
        height: expanded ? root.cfg.pillHeightExpanded : root.cfg.pillHeight
        width: (root.primary ? lockRow.implicitWidth : pillClock.implicitWidth) + padH
        radius: height / 2
        color: "black"
        border.width: 1
        border.color: root.err !== "" ? Qt.alpha(root.pal.warn, 0.8)
                    : Qt.alpha(root.pal.accent, expanded ? 0.28 : 0.06)

        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 220 } }

        SequentialAnimation {
            id: shake
            NumberAnimation { target: pill; property: "shakeX"; to: -14; duration: 55 }
            NumberAnimation { target: pill; property: "shakeX"; to: 12; duration: 70 }
            NumberAnimation { target: pill; property: "shakeX"; to: -8; duration: 65 }
            NumberAnimation { target: pill; property: "shakeX"; to: 5; duration: 60 }
            NumberAnimation { target: pill; property: "shakeX"; to: 0; duration: 55 }
        }

        Text {
            id: pillClock
            anchors.centerIn: parent
            visible: !root.primary
            text: root.hours(root.now) + ":" + ("0" + root.now.getMinutes()).slice(-2)
                  + (root.cfg.clock24h ? "" : (root.now.getHours() < 12 ? " AM" : " PM"))
            color: root.pal.fg
            font.family: root.fontSans
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        Row {
            id: lockRow
            anchors.centerIn: parent
            spacing: 9
            visible: root.primary

            Text {
                id: lockGlyph
                anchors.verticalCenter: parent.verticalCenter
                text: root.busy ? "\u{f0772}" : "\u{f033e}"
                color: root.err !== "" ? root.pal.warn : root.pal.fg
                font.family: root.fontMono
                font.pixelSize: 15
                RotationAnimator on rotation {
                    running: root.busy
                    from: 0; to: 360; duration: 900
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) lockGlyph.rotation = 0
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                readonly property int n: root.busy ? 0 : input.text.length
                text: root.busy ? root.t("Checking…")
                    : n > 0 ? "•".repeat(Math.min(n, 24))
                    : root.err !== "" ? root.err
                    : root.t("Password")
                color: root.err !== "" && n === 0 && !root.busy ? root.pal.warn
                     : n > 0 ? root.pal.fg
                     : Qt.alpha(root.pal.fg, 0.55)
                font.family: n > 0 ? root.fontMono : root.fontSans
                font.pixelSize: n > 0 ? 15 : 14
                font.weight: n > 0 ? Font.Black : Font.Medium
                font.letterSpacing: n > 0 ? 1.5 : 0
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.layoutEnglish
                width: kb.implicitWidth + 12
                height: 18
                radius: 6
                color: Qt.alpha(root.pal.warn, 0.22)
                Text {
                    id: kb
                    anchors.centerIn: parent
                    text: root.layout
                    color: root.pal.warn
                    font.family: root.fontMono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                }
            }
        }

        TextInput {
            id: input
            width: 1
            height: 1
            opacity: 0
            focus: root.primary
            readOnly: !root.primary || root.busy
            echoMode: TextInput.Password
            onAccepted: root.submit()
            onTextChanged: if (text !== "" && root.err !== "") root.err = ""
            Keys.onEscapePressed: text = ""
        }

        MouseArea {
            anchors.fill: parent
            onPressed: if (root.primary) input.forceActiveFocus()
        }
    }
}
