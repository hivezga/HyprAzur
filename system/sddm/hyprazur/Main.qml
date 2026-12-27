// HyprAzur SDDM theme (Qt 6). Preview the way SDDM runs it (system/etc/sddm.conf.d):
//   QT_QUICK_BACKEND=software QT_XCB_GL_INTEGRATION=none sddm-greeter-qt6 --test-mode --theme <this dir>
// It draws without the GPU, so nothing here may need it (no effects, no shaders): right
// after an update replaces the NVIDIA driver, a GPU-drawn greeter aborts until a reboot.
import QtQuick

Rectangle {
  id: root
  width: 1920
  height: 1080
  color: config.background_color || "#2d353b"

  readonly property color fg: config.foreground || "#d3c6aa"
  readonly property color fgDim: config.foreground_dim || "#9da9a0"
  readonly property color accent: config.accent || "#7fbbb3"
  readonly property color errorColor: config.error || "#e67e80"
  readonly property color surface: config.surface || "#cc21272c"
  property string userIcon: ""
  property string userRealName: ""
  // Who logs in: the last user, or the first one if nobody has yet. With more than one user,
  // clicking the name goes to the next.
  property string currentUser: userModel.lastUser || ""
  property var users: []
  // SDDM names some pictures as a path and others as an address, and its own stock face counts as none.
  function picture(icon) {
    const path = String(icon).replace(/^file:\/\//, "")
    return path === "" || path.endsWith("/faces/.face.icon") ? "" : "file://" + path
  }
  function showUser(user) {
    root.currentUser = user.name
    root.userIcon = root.picture(user.icon)
    root.userRealName = user.realName
  }
  function nextUser() {
    root.showUser(root.users[(root.users.findIndex(u => u.name === root.currentUser) + 1) % root.users.length])
    root.failed = false
    password.text = ""
    password.forceActiveFocus()
  }
  // userModel has no lookup by name: walk it once for the names and pictures.
  Repeater {
    model: userModel
    Item {
      Component.onCompleted: {
        const user = { name: model.name, icon: model.icon || "", realName: model.realName || "" }
        root.users = root.users.concat([user])
        if (user.name === root.currentUser || root.currentUser === "") root.showUser(user)
      }
    }
  }
  readonly property string font: config.font || "JetBrainsMono Nerd Font"

  property int sessionIndex: sessionModel.lastIndex
  property var sessions: []
  property bool failed: false

  // Read session names/files from the model, and prefer the uwsm session.
  Repeater {
    model: sessionModel
    Item {
      required property int index
      required property string name
      required property string file
      Component.onCompleted: {
        root.sessions[index] = { name: name, file: file }
        root.sessions = root.sessions.slice()
        if (config.preferredSession && file.endsWith(config.preferredSession)) root.sessionIndex = index
      }
    }
  }

  Connections {
    target: sddm
    function onLoginFailed() {
      root.failed = true
      password.text = ""
      shake.restart()
    }
  }

  // Blurred and dimmed when it's made (login_background in core/src/system.rs).
  Image {
    anchors.fill: parent
    source: config.background || "background.jpg"
    fillMode: Image.PreserveAspectCrop
  }

  // Clock.
  Column {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.topMargin: parent.height * 0.12
    spacing: 4
    Text {
      textFormat: Text.PlainText
      id: time
      anchors.horizontalCenter: parent.horizontalCenter
      color: root.fg
      font.family: root.font
      font.pixelSize: 110
      font.bold: true
      text: Qt.formatTime(new Date(), "HH:mm")
    }
    Text {
      textFormat: Text.PlainText
      id: date
      anchors.horizontalCenter: parent.horizontalCenter
      color: root.fgDim
      font.family: root.font
      font.pixelSize: 22
      text: Qt.formatDate(new Date(), "dddd, d MMMM")
    }
    Timer {
      interval: 1000
      running: true
      repeat: true
      onTriggered: {
        time.text = Qt.formatTime(new Date(), "HH:mm")
        date.text = Qt.formatDate(new Date(), "dddd, d MMMM")
      }
    }
  }

  // Login card.
  Rectangle {
    id: card
    anchors.centerIn: parent
    anchors.verticalCenterOffset: 60
    width: 420
    height: column.implicitHeight + 64
    radius: 20
    color: root.surface
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.08)

    transform: Translate { id: shakeX }
    SequentialAnimation {
      id: shake
      loops: 2
      NumberAnimation { target: shakeX; property: "x"; to: 12; duration: 45 }
      NumberAnimation { target: shakeX; property: "x"; to: -12; duration: 90 }
      NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 45 }
    }

    Column {
      id: column
      anchors.centerIn: parent
      width: parent.width - 64
      spacing: 16

      // The last user's picture (AccountsService / ~/.face.icon; HyprAzur saves it
      // already cut into a circle), else the HyprAzur logo.
      Image {
        anchors.horizontalCenter: parent.horizontalCenter
        source: root.userIcon !== "" ? root.userIcon : "logo.png"
        height: 96
        width: 96
        fillMode: Image.PreserveAspectFit
        smooth: true
        // (Later: not while the picture is still being set.)
        onStatusChanged: if (status === Image.Error && root.userIcon !== "") Qt.callLater(() => { root.userIcon = "" })
      }

      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property bool several: root.users.some(u => u.name !== root.currentUser)
        text: (root.userRealName || root.currentUser || "user") + (several ? "  󰅀" : "")
        color: several && userArea.containsMouse ? root.accent : root.fg
        font.family: root.font
        font.pixelSize: 18
        MouseArea {
          id: userArea
          anchors.fill: parent
          anchors.margins: -6
          enabled: parent.several
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.nextUser()
        }
      }

      // Password field.
      Rectangle {
        width: parent.width
        height: 50
        radius: 25
        color: Qt.rgba(0, 0, 0, 0.25)
        border.width: 2
        border.color: root.failed ? root.errorColor : password.activeFocus ? root.accent : Qt.rgba(1, 1, 1, 0.1)

        TextInput {
          id: password
          anchors.fill: parent
          anchors.leftMargin: 22
          anchors.rightMargin: 22
          verticalAlignment: TextInput.AlignVCenter
          echoMode: TextInput.Password
          passwordCharacter: "●"
          color: root.fg
          font.family: root.font
          font.pixelSize: 16
          focus: true
          onTextChanged: if (text) root.failed = false
          onAccepted: sddm.login(root.currentUser, password.text, root.sessionIndex)
          Component.onCompleted: forceActiveFocus()
        }
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: password.text === ""
          text: root.failed ? "Wrong password" : "Password"
          color: root.failed ? root.errorColor : root.fgDim
          font.family: root.font
          font.pixelSize: 15
        }
      }

      // Session picker: click to cycle.
      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property var current: root.sessions[root.sessionIndex]
        text: "󰍹  " + (current ? current.name : "Session") + "  󰅀"
        color: sessionArea.containsMouse ? root.accent : root.fgDim
        font.family: root.font
        font.pixelSize: 14
        MouseArea {
          id: sessionArea
          anchors.fill: parent
          anchors.margins: -6
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.sessionIndex = (root.sessionIndex + 1) % Math.max(1, sessionModel.rowCount())
        }
      }
    }
  }

  // Power actions.
  Row {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 32
    spacing: 14
    Repeater {
      model: [
        { icon: "󰤄", label: "Suspend", run: () => sddm.suspend(), show: sddm.canSuspend },
        { icon: "󰜉", label: "Restart", run: () => sddm.reboot(), show: true },
        { icon: "󰐥", label: "Shut down", run: () => sddm.powerOff(), show: true }
      ]
      Rectangle {
        required property var modelData
        visible: modelData.show
        width: 48
        height: 48
        radius: 24
        color: area.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : root.surface
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: parent.modelData.icon
          color: parent.modelData.label === "Shut down" ? root.errorColor : root.fg
          font.family: root.font
          font.pixelSize: 20
        }
        MouseArea {
          id: area
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: parent.modelData.run()
        }
      }
    }
  }

  Text {
    textFormat: Text.PlainText
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: 32
    text: sddm.hostName
    color: root.fgDim
    font.family: root.font
    font.pixelSize: 13
  }
}
