import QtQuick

// The first tool that is not a view of something else — it owns running state,
// which is exactly why that state sits in IslandState and not here. Close the
// card, switch monitors, hover the other island: the countdown carries on and
// the trailing capsule keeps showing it.
//
// Two faces, the way the phone does it: nothing armed means the picker, and an
// armed timer means the dial. They are never both up, so the card never has to
// explain which number is the one you are editing.
Item {
    id: root

    property var theme

    readonly property real preferredHeight: 400

    readonly property bool idle: IslandState.timerTotal <= 0
    readonly property bool done: IslandState.timerDone

    // The dial's share of the finished state. Same shape as the capsule's
    // pulse and for the same reason: a value the bindings read, so nothing has
    // to hand a colour or a scale over to an animation and lose its binding.
    // It keeps going after the alarm has rung itself out — the sound says the
    // timer finished, the dial says it is still waiting for you.
    property real donePulse: 0

    SequentialAnimation {
        running: root.done || IslandState.alarmRinging
        loops: Animation.Infinite
        alwaysRunToEnd: true
        onStopped: root.donePulse = 0
        NumberAnimation {
            target: root; property: "donePulse"
            from: 0; to: 1; duration: 460; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root; property: "donePulse"
            from: 1; to: 0; duration: 640; easing.type: Easing.InOutCubic
        }
    }

    readonly property int picked:
        hourWheel.value * 3600 + minWheel.value * 60 + secWheel.value

    function applyPick(secs) {
        hourWheel.setValue(Math.floor(secs / 3600));
        minWheel.setValue(Math.floor((secs % 3600) / 60));
        secWheel.setValue(secs % 60);
    }

    // The wheels are built once and only hidden while a timer runs, so the
    // value survives a start/reset round trip without being re-derived.
    Component.onCompleted: root.applyPick(IslandState.timerPick)

    // A timer can also be started from a keybind or a script, and resetting
    // that one should come back to its length rather than to whatever the
    // wheels happened to be showing. Safe to follow blindly: turning a wheel
    // does not write the pick, only actually starting a timer does.
    Connections {
        target: IslandState
        function onTimerPickChanged() { root.applyPick(IslandState.timerPick); }
    }

    // ── one column of the picker ──────────────────────────────────
    // `theme` is passed in rather than reached for: an inline component does
    // not resolve the enclosing file's ids at runtime, the same trap the
    // clipped card children hit.
    component Wheel: Item {
        id: wheel

        property var theme
        property int count: 60
        // Written by the view, read by the parent. Deliberately one-way — a
        // two-way binding between this and currentIndex snaps back mid-drag.
        property int value: 0

        readonly property real rowH: 34
        readonly property int rows: 5

        function setValue(v) {
            view.currentIndex = Math.max(0, Math.min(wheel.count - 1, Math.round(v)));
        }

        width: 54
        height: rowH * rows

        ListView {
            id: view
            anchors.fill: parent
            model: wheel.count
            clip: true

            // Carried on the view so the delegates can reach them through
            // ListView.view instead of resolving ids up out of the inline
            // component — the same reason the tool takes `theme` as a property.
            // Typed, and resolved here rather than in the delegate: the Loader
            // hands the theme over after construction, so a delegate reading
            // `theme.fg` directly throws on every row of every column first.
            property color wheelFg: wheel.theme ? wheel.theme.fg : "#e0e3e8"
            property string wheelFont: wheel.theme ? wheel.theme.fontClock : "monospace"
            property var wheelFeatures: wheel.theme ? wheel.theme.clockFeatures : ({})
            property real wheelRowH: wheel.rowH

            // What makes it a wheel rather than a list: the view is only ever
            // allowed to rest with a row in the middle band, so a flick always
            // settles on a value and never between two.
            snapMode: ListView.SnapToItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: wheel.rowH * Math.floor(wheel.rows / 2)
            preferredHighlightEnd: wheel.rowH * (Math.floor(wheel.rows / 2) + 1)
            highlightMoveDuration: 220
            highlightMoveVelocity: -1

            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 3200
            maximumFlickVelocity: 2000

            onCurrentIndexChanged: wheel.value = currentIndex

            delegate: Item {
                id: cell
                required property int index
                readonly property var v: cell.ListView.view

                width: v ? v.width : 0
                height: v ? v.wheelRowH : 0

                // Distance from the centre band in rows. Taken from contentY
                // rather than currentIndex so the fade tracks the drag itself
                // instead of jumping a row at a time at each snap.
                readonly property real dist: !v ? 0
                    : Math.abs((cell.index * v.wheelRowH + v.wheelRowH / 2)
                               - (v.contentY + v.height / 2)) / v.wheelRowH

                Text {
                    anchors.centerIn: parent
                    text: ("0" + cell.index).slice(-2)
                    color: cell.v ? cell.v.wheelFg : "#e0e3e8"
                    opacity: Math.max(0.12, 1 - cell.dist * 0.44)
                    scale: Math.max(0.74, 1 - cell.dist * 0.12)
                    font.family: cell.v ? cell.v.wheelFont : "monospace"
                    font.features: cell.v ? cell.v.wheelFeatures : ({})
                    font.pixelSize: 21
                    font.weight: cell.dist < 0.5 ? Font.Black : Font.DemiBold
                }
            }
        }
    }

    // ── alarms ────────────────────────────────────────────────────
    // "" = the list, "new" = a new alarm, anything else = the id being edited.
    property string editId: ""
    property var editDays: []

    function startEdit(a) {
        if (a) {
            editHour.setValue(a.h);
            editMin.setValue(a.m);
            labelField.text = a.label || "";
            root.editDays = (a.days || []).slice();
            root.editId = a.id;
        } else {
            const now = new Date();
            editHour.setValue(now.getHours());
            editMin.setValue(now.getMinutes());
            labelField.text = "";
            root.editDays = [];
            root.editId = "new";
        }
    }
    function saveEdit() {
        const h = editHour.value, m = editMin.value;
        const label = labelField.text.trim();
        if (root.editId === "new") IslandState.alarmAdd(h, m, label, root.editDays);
        else IslandState.alarmUpdate(root.editId, { h: h, m: m, label: label,
                                                    days: root.editDays, on: true });
        root.editId = "";
    }
    function toggleDay(d) {
        const i = root.editDays.indexOf(d);
        const n = root.editDays.slice();
        if (i >= 0) n.splice(i, 1); else n.push(d);
        root.editDays = n;
    }

    component ClockButton: Rectangle {
        id: btn
        property var theme
        property string label: ""
        property string glyph: ""
        property color tint: theme ? theme.fg : "#e0e3e8"
        property bool strong: false
        signal clicked()
        width: 104; height: 34
        radius: 17
        color: Qt.alpha(btn.tint, btnHover.hovered ? (btn.strong ? 0.38 : 0.16)
                                                   : (btn.strong ? 0.22 : 0.07))
        border.width: btn.strong ? 1 : 0
        border.color: Qt.alpha(btn.tint, 0.5)
        Behavior on color { ColorAnimation { duration: 120 } }
        Row {
            anchors.centerIn: parent
            spacing: 6
            Text {
                visible: btn.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: btn.glyph
                color: btn.tint
                font.family: btn.theme ? btn.theme.fontMono : "monospace"
                font.pixelSize: 13
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: btn.label
                color: btn.tint
                font.family: btn.theme ? btn.theme.fontSans : "sans"
                font.pixelSize: IslandState.ts(12)
                font.weight: Font.DemiBold
            }
        }
        HoverHandler { id: btnHover; cursorShape: Qt.PointingHandCursor }
        MouseArea { anchors.fill: parent; onClicked: btn.clicked() }
    }

    // ── Alarm | Timer ─────────────────────────────────────────────
    Rectangle {
        id: tabs
        anchors.top: parent.top
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        width: 224; height: 30
        radius: 15
        color: Qt.alpha(root.theme.fg, 0.07)

        Rectangle {
            y: 2
            x: IslandState.clockTab === "alarm" ? 2 : parent.width / 2 + 2
            width: parent.width / 2 - 4; height: parent.height - 4
            radius: height / 2
            color: Qt.alpha(root.theme.fg, 0.14)
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        Row {
            anchors.fill: parent
            Repeater {
                model: [
                    { id: "alarm", label: I18n.t("Alarm"), glyph: "\u{f0020}" },
                    { id: "timer", label: I18n.t("Timer"), glyph: "\u{f051b}" }
                ]
                Item {
                    id: tab
                    required property var modelData
                    readonly property bool sel: IslandState.clockTab === tab.modelData.id
                    // A tab with something live behind it says so, so a
                    // ringing alarm is never hidden behind the timer face.
                    readonly property bool live: tab.modelData.id === "alarm"
                        ? (IslandState.alarmRinging || IslandState.alarmSnoozed)
                        : IslandState.timerTotal > 0
                    width: tabs.width / 2; height: tabs.height
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.glyph
                            color: tab.live ? root.theme.tertiary
                                 : (tab.sel ? root.theme.fg : root.theme.muted)
                            font.family: root.theme.fontMono
                            font.pixelSize: 13
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.label
                            color: tab.sel ? root.theme.fg : root.theme.muted
                            font.family: root.theme.fontSans
                            font.pixelSize: IslandState.ts(12)
                            font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: IslandState.clockTab = tab.modelData.id
                    }
                }
            }
        }
    }

    Item {
        id: alarmPane
        anchors.fill: parent
        anchors.topMargin: 46
        visible: IslandState.clockTab === "alarm"

        // ── ringing ───────────────────────────────────────────────
        Column {
            anchors.centerIn: parent
            spacing: 14
            visible: IslandState.alarmRinging

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "\u{f0020}"
                color: root.theme.tertiary
                scale: 1 + 0.12 * root.donePulse
                rotation: 10 * Math.sin(root.donePulse * Math.PI * 2)
                font.family: root.theme.fontMono
                font.pixelSize: 40
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: IslandState.alarmRingText
                color: root.theme.fg
                font.family: root.theme.fontClock
                font.features: root.theme.clockFeatures
                font.pixelSize: 56
                font.weight: Font.Black
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: IslandState.alarmRingLabel || I18n.t("Alarm")
                color: Qt.alpha(root.theme.muted, 0.95)
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(13)
                font.weight: Font.DemiBold
            }
            Item { width: 1; height: 4 }
            ClockButton {
                anchors.horizontalCenter: parent.horizontalCenter
                theme: root.theme
                width: 216
                strong: true
                tint: root.theme.tertiary
                glyph: "\u{f04b2}"
                label: I18n.t("Snooze %1m").arg(IslandState.alarmSnoozeMins)
                onClicked: IslandState.alarmSnooze()
            }
            ClockButton {
                anchors.horizontalCenter: parent.horizontalCenter
                theme: root.theme
                width: 216
                glyph: "\u{f04db}"
                label: I18n.t("Stop")
                onClicked: IslandState.alarmStop()
            }
        }

        // ── list ──────────────────────────────────────────────────
        Item {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.bottomMargin: 8
            visible: !IslandState.alarmRinging && root.editId === ""

            Item {
                id: listHead
                width: parent.width
                height: 30

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: IslandState.alarmNext
                        ? I18n.t("Next alarm in %1").arg(
                              IslandState.alarmInText(IslandState.alarmNext.at - IslandState.alarmNow))
                        : I18n.t("No alarms on")
                    color: Qt.alpha(root.theme.muted, 0.9)
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(11)
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30; height: 30; radius: 15
                    color: Qt.alpha(root.theme.tertiary, addHover.hovered ? 0.38 : 0.2)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text {
                        anchors.centerIn: parent
                        text: "\u{f0415}"
                        color: root.theme.tertiary
                        font.family: root.theme.fontMono
                        font.pixelSize: 16
                    }
                    HoverHandler { id: addHover; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: root.startEdit(null) }
                }
            }

            Rectangle {
                id: snoozeBar
                anchors.top: listHead.bottom
                anchors.topMargin: 6
                width: parent.width
                height: IslandState.alarmSnoozed ? 38 : 0
                visible: IslandState.alarmSnoozed
                radius: 12
                color: Qt.alpha(root.theme.tertiary, 0.14)
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f04b2}"
                        color: root.theme.tertiary
                        font.family: root.theme.fontMono
                        font.pixelSize: 14
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("%1 snoozed · rings in %2")
                                  .arg(IslandState.alarmSnoozeText)
                                  .arg(IslandState.timerFmt(IslandState.alarmSnoozeLeft))
                        color: root.theme.fg
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }
                ClockButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    theme: root.theme
                    width: 70; height: 30
                    label: I18n.t("Stop")
                    onClicked: IslandState.alarmStop()
                }
            }

            ListView {
                id: alarmList
                anchors.top: snoozeBar.bottom
                anchors.topMargin: 6
                anchors.bottom: parent.bottom
                width: parent.width
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                // Held back until the theme has arrived, for the same reason
                // the wheels resolve theirs on the view.
                model: root.theme ? IslandState.alarms : []

                delegate: Item {
                    id: row
                    required property var modelData
                    width: alarmList.width
                    height: 62

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: rowHover.hovered ? Qt.alpha(root.theme.fg, 0.07) : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: rowSwitch.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0
                        Text {
                            text: IslandState.alarmHm(row.modelData.h, row.modelData.m)
                            color: row.modelData.on ? root.theme.fg : Qt.alpha(root.theme.muted, 0.6)
                            font.family: root.theme.fontClock
                            font.features: root.theme.clockFeatures
                            font.pixelSize: 30
                            font.weight: Font.Black
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: [row.modelData.label || I18n.t("Alarm"),
                                   IslandState.alarmRepeatText(row.modelData.days)]
                                  .filter(x => x !== "").join(", ")
                            color: Qt.alpha(root.theme.muted, row.modelData.on ? 0.95 : 0.55)
                            font.family: root.theme.fontSans
                            font.pixelSize: IslandState.ts(11)
                        }
                    }
                    HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.startEdit(row.modelData)
                    }
                    ToggleSwitch {
                        id: rowSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        theme: root.theme
                        checked: row.modelData.on
                        onToggled: IslandState.alarmSetOn(row.modelData.id, !row.modelData.on)
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        height: 1
                        color: Qt.alpha(root.theme.fg, 0.06)
                    }
                }
            }

            Column {
                anchors.centerIn: alarmList
                spacing: 6
                visible: IslandState.alarms.length === 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "\u{f0020}"
                    color: Qt.alpha(root.theme.muted, 0.5)
                    font.family: root.theme.fontMono
                    font.pixelSize: 34
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.t("No alarms yet · + adds one")
                    color: Qt.alpha(root.theme.muted, 0.8)
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(12)
                }
            }
        }

        // ── editor ────────────────────────────────────────────────
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: !IslandState.alarmRinging && root.editId !== ""

            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 200
                height: editHour.height

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: editHour.rowH
                    radius: 10
                    color: Qt.alpha(root.theme.fg, 0.08)
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 14
                    Wheel { id: editHour; theme: root.theme; count: 24 }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ":"
                        color: root.theme.fg
                        font.family: root.theme.fontClock
                        font.pixelSize: 21
                        font.weight: Font.Black
                    }
                    Wheel { id: editMin; theme: root.theme; count: 60 }
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Repeater {
                    model: IslandState.alarmDayOrder
                    Rectangle {
                        id: chip
                        required property int modelData
                        readonly property bool sel: root.editDays.indexOf(chip.modelData) >= 0
                        width: 34; height: 30; radius: 15
                        color: chip.sel ? Qt.alpha(root.theme.tertiary, dayHover.hovered ? 0.42 : 0.3)
                                        : Qt.alpha(root.theme.fg, dayHover.hovered ? 0.14 : 0.07)
                        border.width: chip.sel ? 1 : 0
                        border.color: Qt.alpha(root.theme.tertiary, 0.5)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: IslandState.alarmDayShort(chip.modelData)
                            color: chip.sel ? root.theme.tertiary : root.theme.muted
                            font.family: root.theme.fontSans
                            font.pixelSize: IslandState.ts(11)
                            font.weight: Font.DemiBold
                        }
                        HoverHandler { id: dayHover; cursorShape: Qt.PointingHandCursor }
                        MouseArea { anchors.fill: parent; onClicked: root.toggleDay(chip.modelData) }
                    }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.editDays.length === 0 ? I18n.t("Rings once")
                    : I18n.t("Repeats: %1").arg(IslandState.alarmRepeatText(root.editDays))
                color: Qt.alpha(root.theme.muted, 0.85)
                font.family: root.theme.fontSans
                font.pixelSize: IslandState.ts(10)
            }

            ComposerField {
                id: labelField
                anchors.horizontalCenter: parent.horizontalCenter
                width: 280
                theme: root.theme
                placeholder: I18n.t("Label")
                onSubmitted: root.saveEdit()
                onCancelled: root.editId = ""
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                ClockButton {
                    theme: root.theme
                    width: 86
                    label: I18n.t("Cancel")
                    onClicked: root.editId = ""
                }
                ClockButton {
                    visible: root.editId !== "new"
                    theme: root.theme
                    width: 86
                    tint: root.theme.error
                    label: I18n.t("Delete")
                    onClicked: { IslandState.alarmDelete(root.editId); root.editId = ""; }
                }
                ClockButton {
                    theme: root.theme
                    width: 86
                    strong: true
                    tint: root.theme.tertiary
                    label: I18n.t("Save")
                    onClicked: root.saveEdit()
                }
            }
        }
    }

    Item {
        id: timerPane
        anchors.fill: parent
        anchors.topMargin: 46
        visible: IslandState.clockTab === "timer"

    // ── picker face ───────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        spacing: 18
        visible: root.idle

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 306
            height: hourWheel.height

            // The selected row reads as one band across all three columns,
            // which is what tells you the three numbers are a single value.
            Rectangle {
                anchors.centerIn: parent
                width: parent.width
                height: hourWheel.rowH
                radius: 10
                color: Qt.alpha(root.theme.fg, 0.08)
            }

            // Spelled out rather than driven by a Repeater: three columns is
            // the whole model, and the ids are what everything else reads.
            Row {
                anchors.centerIn: parent
                spacing: 0

                Item {
                    width: 102
                    height: hourWheel.height

                    Wheel {
                        id: hourWheel
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        theme: root.theme
                        count: 24
                    }
                    Text {
                        anchors.left: hourWheel.right
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("h")
                        color: Qt.alpha(root.theme.muted, 0.9)
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }

                Item {
                    width: 102
                    height: minWheel.height

                    Wheel {
                        id: minWheel
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        theme: root.theme
                        count: 60
                    }
                    Text {
                        anchors.left: minWheel.right
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("m")
                        color: Qt.alpha(root.theme.muted, 0.9)
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }

                Item {
                    width: 102
                    height: secWheel.height

                    Wheel {
                        id: secWheel
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        theme: root.theme
                        count: 60
                    }
                    Text {
                        anchors.left: secWheel.right
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("s")
                        color: Qt.alpha(root.theme.muted, 0.9)
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }
            }
        }

        // ── presets ───────────────────────────────────────────────
        // Still one click to a running timer. They fill the wheels on the way
        // through so a later Reset comes back to the length you last used.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6

            Repeater {
                model: [
                    { label: I18n.t("%1m").arg(1), secs: 60 },
                    { label: I18n.t("%1m").arg(5), secs: 300 },
                    { label: I18n.t("%1m").arg(10), secs: 600 },
                    { label: I18n.t("%1m").arg(25), secs: 1500 },
                    { label: I18n.t("%1m").arg(45), secs: 2700 }
                ]
                Rectangle {
                    required property var modelData
                    width: 50; height: 28
                    radius: 14
                    color: presetHover.hovered ? Qt.alpha(root.theme.accent, 0.28)
                                               : Qt.alpha(root.theme.fg, 0.07)
                    border.width: 1
                    border.color: presetHover.hovered ? Qt.alpha(root.theme.accent, 0.45)
                                                      : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: presetHover.hovered ? root.theme.accent : root.theme.fg
                        font.family: root.theme.fontMono
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    HoverHandler { id: presetHover; cursorShape: Qt.PointingHandCursor }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.applyPick(modelData.secs);
                            IslandState.timerStart(modelData.secs);
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 216; height: 34
            radius: 17
            opacity: root.picked > 0 ? 1 : 0.4
            color: Qt.alpha(root.theme.tertiary, startHover.hovered && root.picked > 0 ? 0.38 : 0.22)
            border.width: 1
            border.color: Qt.alpha(root.theme.tertiary, 0.5)
            Behavior on color { ColorAnimation { duration: 120 } }

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u{f040a}"
                    color: root.theme.tertiary
                    font.family: root.theme.fontMono
                    font.pixelSize: 13
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.picked > 0 ? I18n.t("Start %1").arg(IslandState.timerFmt(root.picked))
                                          : I18n.t("Start")
                    color: root.theme.tertiary
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(12)
                    font.weight: Font.DemiBold
                }
            }
            HoverHandler { id: startHover; cursorShape: Qt.PointingHandCursor }
            MouseArea {
                anchors.fill: parent
                enabled: root.picked > 0
                onClicked: IslandState.timerStart(root.picked)
            }
        }
    }

    // ── running face ──────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        spacing: 18
        visible: !root.idle

        // ── dial ──────────────────────────────────────────────────
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 132; height: 132
            scale: 1 + 0.05 * root.donePulse

            RingProgress {
                anchors.fill: parent
                thickness: 5 + 2 * root.donePulse
                progress: IslandState.timerProgress
                // A finished dial is a full ring, and grey would read as
                // paused. Paused is the only state that stays muted.
                ring: root.done
                    ? Qt.alpha(root.theme.tertiary, 0.55 + 0.45 * root.donePulse)
                    : (IslandState.timerRunning ? root.theme.tertiary : root.theme.muted)
                track: root.theme.fg
                trackAlpha: 0.12
            }

            Column {
                anchors.centerIn: parent
                spacing: 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: IslandState.timerText
                    color: root.done ? root.theme.tertiary : root.theme.fg
                    font.family: root.theme.fontClock
                    font.features: root.theme.clockFeatures
                    font.pixelSize: 30
                    font.weight: Font.Black
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.done
                        ? (IslandState.timerAlarming ? I18n.t("ringing") : I18n.t("done"))
                        : (IslandState.timerRunning ? I18n.t("running") : I18n.t("paused"))
                    color: root.done
                        ? Qt.alpha(root.theme.tertiary, 0.6 + 0.4 * root.donePulse)
                        : Qt.alpha(root.theme.muted, 0.9)
                    font.family: root.theme.fontSans
                    font.pixelSize: IslandState.ts(10)
                    font.weight: Font.DemiBold
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: I18n.t("of %1").arg(IslandState.timerFmt(IslandState.timerTotal))
            color: Qt.alpha(root.theme.muted, 0.75)
            font.family: root.theme.fontMono
            font.pixelSize: 11
        }

        // ── transport ─────────────────────────────────────────────
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8

            Rectangle {
                width: 104; height: 34
                radius: 17
                color: Qt.alpha(root.theme.tertiary, playHover.hovered ? 0.38 : 0.22)
                border.width: 1
                border.color: Qt.alpha(root.theme.tertiary, 0.5)
                Behavior on color { ColorAnimation { duration: 120 } }

                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: IslandState.timerRunning ? "\u{f03e4}" : "\u{f040a}"
                        color: root.theme.tertiary
                        font.family: root.theme.fontMono
                        font.pixelSize: 13
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        // A finished timer used to leave this button dead —
                        // toggle refuses to resume from zero. Repeating the
                        // length you just ran is the only thing it can mean.
                        text: root.done ? I18n.t("Repeat")
                            : (IslandState.timerRunning ? I18n.t("Pause") : I18n.t("Start"))
                        color: root.theme.tertiary
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }
                HoverHandler { id: playHover; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.done) IslandState.timerStart(IslandState.timerTotal);
                        else IslandState.timerToggle();
                    }
                }
            }

            Rectangle {
                width: 104; height: 34
                radius: 17
                color: Qt.alpha(root.theme.fg, resetHover.hovered ? 0.16 : 0.07)
                Behavior on color { ColorAnimation { duration: 120 } }

                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f0450}"
                        color: root.theme.muted
                        font.family: root.theme.fontMono
                        font.pixelSize: 13
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("Reset")
                        color: root.theme.muted
                        font.family: root.theme.fontSans
                        font.pixelSize: IslandState.ts(12)
                        font.weight: Font.DemiBold
                    }
                }
                HoverHandler { id: resetHover; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent
                    onClicked: IslandState.timerReset()
                }
            }
        }
    }
    }
}
