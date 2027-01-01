// Login screen in Supernova, Red on Black.
import QtQuick
import "words.js" as Words

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#030304"

    readonly property color accent: "#e5383b"
    readonly property color ink: "#e9e9ec"
    property int session: sessionModel.lastIndex
    property string message: ""
    // In the language of the system; words.js is made from the desktop's word book (tools/login-words.py).
    function t(text) { return Words.t(text, Qt.locale().name); }

    // Click your name; only a computer without a list of people asks for it.
    readonly property string who: people.count > 0 ? (people.currentItem ? people.currentItem.login : "") : user.text

    function login() {
        message = "";
        sddm.login(who, password.text, session);
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.message = root.t("Wrong user name or password");
            password.text = "";
            password.input.forceActiveFocus();
        }
    }

    Image {
        anchors.fill: parent
        source: "background.jpg"
        fillMode: Image.PreserveAspectCrop
    }

    component Box: Rectangle {
        id: box
        property alias input: field
        property alias text: field.text
        property string hint
        property real room: 18          // kept free at the right end
        width: 320
        height: 46
        radius: 23
        color: "#d9060607"
        border.width: 1
        border.color: field.activeFocus ? root.accent : "#26262a"
        TextInput {
            id: field
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: box.room
            verticalAlignment: TextInput.AlignVCenter
            color: root.ink
            font.pixelSize: 16
            clip: true
            activeFocusOnTab: true
            onAccepted: root.login()
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text === ""
                text: box.hint
                color: root.ink
                opacity: 0.45
                font.pixelSize: 14
            }
        }
    }

    Column {
        x: parent.width * 0.12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        Text {
            id: clock
            color: root.ink
            font.pixelSize: 72
            font.bold: true
            function tick() { text = Qt.formatDateTime(new Date(), "HH:mm"); }
            Component.onCompleted: tick()
            Timer { running: true; repeat: true; interval: 5000; onTriggered: clock.tick() }
        }
        Text { text: "Avola Starhaven"; color: root.accent; font.pixelSize: 18 }
        ListView {
            id: people
            width: 320
            height: Math.min(count, 4) * 54 - (count > 0 ? 6 : 0)
            visible: count > 0
            clip: true
            spacing: 6
            model: userModel
            currentIndex: Math.max(0, userModel.lastIndex)
            highlightMoveDuration: 0
            boundsBehavior: Flickable.StopAtBounds
            // Tab comes here too: up and down choose, Enter goes on to the password.
            activeFocusOnTab: true
            onCurrentIndexChanged: password.text = ""
            Keys.onReturnPressed: password.input.forceActiveFocus()
            Keys.onEnterPressed: password.input.forceActiveFocus()
            Keys.onSpacePressed: password.input.forceActiveFocus()
            delegate: Rectangle {
                id: person
                required property int index
                required property string name
                required property string realName
                readonly property string login: name
                readonly property bool chosen: ListView.isCurrentItem
                width: 320
                height: 48
                radius: 24
                color: chosen ? "#d92a1113" : hover.containsMouse ? "#d91c1c1f" : "#d9060607"
                border.width: chosen && people.activeFocus ? 2 : 1
                border.color: chosen ? (people.activeFocus ? root.ink : root.accent) : "#26262a"
                Rectangle {
                    id: badge
                    x: 7
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    height: 34
                    radius: 17
                    color: person.chosen ? root.accent : "#26262a"
                    Text {
                        anchors.centerIn: parent
                        text: (person.realName || person.name).charAt(0).toUpperCase()
                        textFormat: Text.PlainText
                        color: person.chosen ? "#0a0a0a" : root.ink
                        font.pixelSize: 16
                        font.bold: true
                    }
                }
                Text {
                    anchors.left: badge.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: person.realName || person.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.ink
                    font.pixelSize: 16
                }
                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        if (!person.chosen) password.text = "";
                        root.message = "";
                        people.currentIndex = person.index;
                        password.input.forceActiveFocus();
                    }
                }
            }
        }
        Box {
            id: user
            hint: root.t("User name")
            visible: people.count === 0
            input.KeyNavigation.tab: password.input
        }
        Box {
            id: password
            property bool shown: false
            hint: root.t("Password")
            room: 98
            input.echoMode: shown ? TextInput.Normal : TextInput.Password
            input.Keys.onUpPressed: people.decrementCurrentIndex()
            input.Keys.onDownPressed: people.incrementCurrentIndex()
            Text {
                id: show
                anchors.right: enter.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                visible: password.text !== ""
                text: password.shown ? root.t("Hide") : root.t("Show")
                color: root.ink
                opacity: activeFocus ? 1 : 0.7
                font.pixelSize: 12
                font.underline: activeFocus
                activeFocusOnTab: true
                function use() {
                    password.shown = !password.shown;
                    password.input.forceActiveFocus();
                }
                Keys.onReturnPressed: use()
                Keys.onEnterPressed: use()
                Keys.onSpacePressed: use()
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    onClicked: show.use()
                }
            }
            // The same as the Enter key.
            Rectangle {
                id: enter
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                radius: 17
                color: press.containsMouse || activeFocus ? Qt.lighter(root.accent, 1.2) : root.accent
                border.width: activeFocus ? 2 : 0
                border.color: root.ink
                activeFocusOnTab: true
                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                Keys.onSpacePressed: root.login()
                Canvas {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    onPaint: {
                        const c = getContext("2d");
                        c.strokeStyle = "#0a0a0a";
                        c.lineWidth = 2.2;
                        c.lineCap = c.lineJoin = "round";
                        c.beginPath();
                        c.moveTo(2, 8); c.lineTo(14, 8);
                        c.moveTo(9, 3); c.lineTo(14, 8); c.lineTo(9, 13);
                        c.stroke();
                    }
                }
                MouseArea {
                    id: press
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.login()
                }
            }
        }
        Text { text: root.message; color: "#f6c453"; font.pixelSize: 13 }
        Row {
            spacing: 8
            Repeater {
                model: [["Sleep", 1], ["Restart", 2], ["Shut down", 3]]
                Rectangle {
                    id: button
                    required property var modelData
                    width: label.width + 26
                    height: 32
                    radius: 16
                    color: "#d91c1c1f"
                    border.width: activeFocus ? 2 : 0
                    border.color: root.ink
                    activeFocusOnTab: true
                    function use() {
                        const what = modelData[1];
                        if (what === 1) sddm.suspend();
                        else if (what === 2) sddm.reboot();
                        else sddm.powerOff();
                    }
                    Keys.onReturnPressed: use()
                    Keys.onEnterPressed: use()
                    Keys.onSpacePressed: use()
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: root.t(button.modelData[0])
                        color: root.ink
                        font.pixelSize: 13
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: button.use()
                    }
                }
            }
        }
    }

    // Weston announces the pointer with the number 0 and Qt then shows none at all:
    // clicks work, but nobody sees where. So the screen draws its own.
    Item {
        anchors.fill: parent
        z: 100
        HoverHandler {
            id: mouse
            blocking: false
            cursorShape: Qt.BlankCursor
        }
        Canvas {
            id: arrow
            x: mouse.point.position.x - 1
            y: mouse.point.position.y - 1
            width: Math.max(26, Math.round(root.height / 42))
            height: width
            visible: mouse.hovered
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                c.scale(width / 24, width / 24);
                c.beginPath();
                c.moveTo(1, 1); c.lineTo(1, 18); c.lineTo(5.6, 14); c.lineTo(8.6, 21);
                c.lineTo(11.6, 19.8); c.lineTo(8.7, 13); c.lineTo(14.6, 13);
                c.closePath();
                c.fillStyle = "#0a0a0a";
                c.fill();
                c.strokeStyle = "#ffffff";
                c.lineWidth = 1.5;
                c.lineJoin = "round";
                c.stroke();
            }
        }
    }

    Component.onCompleted: (people.count > 0 ? password.input : user.input).forceActiveFocus()
}
