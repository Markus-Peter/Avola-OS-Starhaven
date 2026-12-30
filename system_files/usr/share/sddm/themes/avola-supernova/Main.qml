// Login screen in Supernova, Red on Black.
import QtQuick

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#030304"

    readonly property color accent: "#e5383b"
    readonly property color ink: "#e9e9ec"
    property int session: sessionModel.lastIndex
    property string message: ""

    function login() {
        message = "";
        sddm.login(user.text, password.text, session);
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.message = "Wrong user name or password";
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
        width: 320
        height: 42
        radius: 21
        color: "#d9060607"
        border.width: 1
        border.color: field.activeFocus ? root.accent : "#26262a"
        TextInput {
            id: field
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            verticalAlignment: TextInput.AlignVCenter
            color: root.ink
            font.pixelSize: 16
            clip: true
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
        // More than one person: click your name.
        Flow {
            width: 320
            spacing: 8
            visible: people.count > 1
            Repeater {
                id: people
                model: userModel
                Rectangle {
                    id: person
                    required property string name
                    required property string realName
                    width: who.width + 26
                    height: 32
                    radius: 16
                    color: user.text === name ? root.accent : "#d91c1c1f"
                    Text {
                        id: who
                        anchors.centerIn: parent
                        text: person.realName || person.name
                        textFormat: Text.PlainText
                        color: user.text === person.name ? "#0a0a0a" : root.ink
                        font.pixelSize: 13
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            user.text = person.name;
                            password.input.forceActiveFocus();
                        }
                    }
                }
            }
        }
        Box {
            id: user
            hint: "User name"
            text: userModel.lastUser
            input.KeyNavigation.tab: password.input
        }
        Box {
            id: password
            hint: "Password"
            input.echoMode: TextInput.Password
            input.KeyNavigation.tab: user.input
        }
        Text { text: root.message; color: "#f6c453"; font.pixelSize: 13 }
        Row {
            spacing: 8
            Repeater {
                model: [["Log in", 0], ["Sleep", 1], ["Restart", 2], ["Shut down", 3]]
                Rectangle {
                    id: button
                    required property var modelData
                    width: label.width + 26
                    height: 32
                    radius: 16
                    color: modelData[1] === 0 ? root.accent : "#d91c1c1f"
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: button.modelData[0]
                        color: button.modelData[1] === 0 ? "#0a0a0a" : root.ink
                        font.pixelSize: 13
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            const what = button.modelData[1];
                            if (what === 0) root.login();
                            else if (what === 1) sddm.suspend();
                            else if (what === 2) sddm.reboot();
                            else sddm.powerOff();
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        // Nobody has logged in yet and there is only one person: the name is clear.
        if (user.text === "" && people.count === 1) user.text = people.itemAt(0).name;
        (user.text === "" ? user.input : password.input).forceActiveFocus();
    }
}
