import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// You: picture, name, password, and what your account can do.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var info: Account.info
  property bool editingName: false

  Component.onCompleted: Account.refresh()

  // Header: picture, name, username.
  Rectangle {
    Layout.fillWidth: true
    implicitHeight: 150
    radius: Theme.radius + 2
    color: Theme.alpha(Theme.foreground, 0.045)
    border.width: 1
    border.color: Theme.border

    RowLayout {
      anchors.fill: parent
      anchors.margins: 22
      spacing: 22

      Item {
        Layout.preferredWidth: 104
        Layout.preferredHeight: 104
        Avatar { anchors.fill: parent; size: 104 }
        // Click the picture to change it.
        Rectangle {
          anchors.fill: parent
          radius: width / 2
          color: Theme.alpha(Theme.backgroundDarker, 0.55)
          opacity: pic.containsMouse ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
          Glyph { anchors.centerIn: parent; text: "󰄀"; size: 26; color: Theme.foreground }
        }
        MouseArea { id: pic; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Account.choosePicture() }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        Text {
          textFormat: Text.PlainText
          text: Account.name
          color: Theme.foreground
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontXl
          font.weight: Font.Bold
        }
        Text {
          textFormat: Text.PlainText
          text: Account.user + (page.info.admin ? "  ·  Administrator" : "  ·  Standard account")
          color: Theme.foregroundDim
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontSm + 1
        }
        RowLayout {
          Layout.topMargin: 8
          spacing: 6
          PushButton { text: "Change picture…"; icon: "󰄀"; onClicked: Account.choosePicture() }
          PushButton { text: "Use my initials"; onClicked: Account.useInitials() }
          PushButton { visible: !!page.info.picture; text: "Remove"; destructive: true; onClicked: Account.removePicture() }
        }
      }
    }
  }

  Banner {
    Layout.fillWidth: true
    visible: Account.error !== ""
    icon: "󰀦"
    tint: Theme.red
    text: Account.error
    onDismissed: Account.error = ""
  }

  SettingsGroup {
    title: "About you"
    footer: "Your picture shows on the lock screen and, after Login & Boot → Apply, on the login screen."

    TextRow {
      anchor: "account.name"
      title: "Name"
      help: "Your full name, shown on the login and lock screens and in apps (your username stays the same)."
      value: Account.name
      fieldWidth: 260
      onCommitted: t => { if (t.trim() && t.trim() !== Account.name) Account.setName(t.trim()) }
    }
    InfoRow {
      title: "Username"
      help: "The name you log in with, and the name of your home folder. Changing it isn't safe while you're logged in, so it isn't offered here."
      value: Account.user
      mono: true
    }
    InfoRow { title: "Home folder"; value: page.info.home || ""; mono: true }
    SwitchRow {
      key: "lock.avatar"
      title: "Show my picture on the lock screen"
    }
  }

  SettingsGroup {
    title: "Sign-in"

    ButtonRow {
      anchor: "account.password"
      title: "Password"
      subtitle: "Opens a terminal: type your current password, then the new one twice"
      help: "Changes the password for logging in, unlocking the screen and sudo. Choose something long you can remember — a few unrelated words work well."
      buttonText: "Change…"
      onPressed: Cli.term(["passwd"], { hold: true })
    }
    InfoRow {
      title: "Log in without a password"
      help: "When you're in the <b>nopasswdlogin</b> group, the login screen lets you in without typing your password (CachyOS sets this up when you choose it during installation). The lock screen and sudo still ask for it. To change it: <i>sudo gpasswd -d " + Account.user + " nopasswdlogin</i>."
      value: page.info.passwordlessLogin ? "On" : "Off"
    }
    InfoRow {
      title: "Automatic login"
      help: "The login screen skips straight to your desktop at startup. Set in /etc/sddm.conf.d (Autologin section)."
      value: page.info.autologin ? "On" : "Off"
    }
    NavRow {
      title: "Password attempts and lockout"
      onClicked: page.nav.open("loginboot", "login.faillock")
    }
  }

  SettingsGroup {
    title: "Your account"

    InfoRow {
      title: "Account type"
      help: "An <b>administrator</b> (member of the <i>wheel</i> group) can install software and change system settings with their password (sudo). A standard account can't."
      value: page.info.admin ? "Administrator" : "Standard"
    }
    InfoRow {
      title: "Groups"
      help: "Groups give your account access to things: <i>wheel</i> = administrator, <i>audio</i>/<i>video</i> = devices, <i>storage</i> = drives, <i>network</i> = network settings."
      value: (page.info.groups || []).join(", ")
    }
    NavRow {
      title: "Login shell"
      value: (page.info.shell || "").split("/").pop()
      onClicked: page.nav.open("terminal", "")
    }
  }
}
