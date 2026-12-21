import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Polkit
import "../menu" as Menu
import "../../"
import "touchid_model.js" as TouchModel
import "../bar/components/marks.js" as Marks

// Polkit authentication agent. Without one, GUI admin prompts (and pkexec) failed silently.
// One small card under the bar on the focused screen: Enter submits, Esc cancels, Ctrl+R shows the password, a wrong
// password shakes and clears.
// PAM asks for the finger first (pam_fprintd, 3 tries / 30 s), then the password: until then the pill is off and the
// orb tells what happens. A shut lid skips that wait (asahi-lid-closed in system-auth): the reader is inside the lid.
Scope {
  id: root

  // shell.qml: the TouchIdPrompt. Its state also runs for our own verify (kind polkit, hidden in its card).
  property var touchId: null
  readonly property var touch: root.touchId && root.touchId.st.suppressed && root.touchId.st.info
    && root.touchId.st.info.kind === "polkit" ? root.touchId.st : TouchModel.initial()
  // Shut lid: the card does not offer the finger. False until this request's read returns.
  property bool laptopClosed: false
  property bool lidAgain: false
  readonly property var touchView: {
    if (root.laptopClosed) return {
      orb: "off", tone: "", strong: "",
      hint: root.flow && root.flow.isResponseRequired ? "Type your password" : "Lid shut · password"
    }
    const v = TouchModel.view(root.touch)
    if (v.orb !== "off") return v
    return { orb: "off", tone: "", strong: "", hint: root.flow && root.flow.isResponseRequired ? "Type your password" : "" }
  }

  readonly property var flow: agent.flow
  property var authScreen: null
  function readLid() {
    if (!root.flow) return
    if (lidProc.running) { root.lidAgain = true; return }
    lidProc.running = true
  }
  onFlowChanged: {
    root.reveal = false   // a new request, or the end of one (Cancel too)
    root.laptopClosed = false
    if (!flow) return
    const mon = Hyprland.focusedMonitor
    authScreen = (mon && Quickshell.screens.find(s => s.name === mon.name)) || Quickshell.screens[0] || null
    root.readLid()
  }
  Process {
    id: lidProc
    command: [Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-lid-closed"]
    stdout: StdioCollector { id: lidOut; waitForEnd: true }
    onExited: {
      root.laptopClosed = String(lidOut.text || "").trim() === "closed"
      if (!root.lidAgain) return
      root.lidAgain = false
      if (root.flow) lidProc.running = true
    }
  }
  property bool wrong: false
  // The eye / Ctrl+R: the typed password in plain text. Masked again on submit, a wrong password and each request.
  property bool reveal: false

  // pkexec: the command on its own line (the action id is always org.freedesktop.policykit.exec; the message only
  // repeats the command), and "Authorize Claude to run" + the Claude mark when Claude Code asked (asahi-polkit-requester:
  // a claude ancestor or CLAUDECODE=1; a hint, not proof). Idea: omarchy 5318bda.
  readonly property string cmdline: {
    const m = /^Authentication is needed to run `(.*)' as /.exec(root.flow ? root.flow.message : "")
    return m ? m[1] : ""
  }
  property bool byClaude: false
  onCmdlineChanged: {
    root.byClaude = false
    if (root.cmdline) requester.running = true
  }
  Process {
    id: requester
    command: [Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-polkit-requester"]
    stdout: StdioCollector { onStreamFinished: root.byClaude = text.trim() === "claude" }
  }

  PolkitAgent {
    id: agent
    path: "/org/asahi/PolkitAgent"
  }

  Connections {
    target: root.flow
    function onAuthenticationFailed() {
      root.wrong = true
      root.reveal = false
      field.text = ""
      shake.restart()
      wrongTimer.restart()
    }
  }
  Timer { id: wrongTimer; interval: 1500; onTriggered: root.wrong = false }

  function submit() {
    if (!root.flow || !root.flow.isResponseRequired) return
    root.flow.submit(field.text)
    field.text = ""
    root.reveal = false
  }

  readonly property bool shown: agent.isActive && root.flow !== null

  // A small card under the bar, where the Touch ID card drops (his pick 2026-12-01: no notch island, no dimmed and
  // blurred desktop). Orb + who asks + the command, then the password pill with Cancel / Authenticate in one row.
  PanelWindow {
    id: win
    visible: root.shown || card.opacity > 0   // mapped until the exit faded it (no unmap / remap ghost)
    screen: root.authScreen
    color: "transparent"
    // Normal + zone 0: just below the bar's exclusive zone (the notch floor), above windows.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "quickshell-polkit"
    anchors { top: true }
    margins { top: 8 }
    implicitWidth: 440
    implicitHeight: col.implicitHeight + 28
    onVisibleChanged: if (visible) { root.wrong = false; field.text = ""; field.forceActiveFocus() }
    // Esc cancels in every phase: while Touch ID goes first the field is off, so its own Esc never fired and the
    // exclusive keyboard stayed held until a click on Cancel.
    Shortcut {
      sequences: ["Escape"]
      enabled: root.shown
      onActivated: if (root.flow) root.flow.cancelAuthenticationRequest()
    }

    // Enter / exit like every popup card (MenuPopIn / MenuPopOut), dropping out of the notch like the Touch ID card.
    Connections {
      target: root
      function onShownChanged() { if (root.shown) { popOut.stop(); popIn.restart() } else { popIn.stop(); popOut.restart() } }
    }
    Menu.MenuPopIn { id: popIn; target: card }
    Menu.MenuPopOut { id: popOut; target: card }

    Menu.MenuPopupCard {
      id: card
      anchors.fill: parent
      border.color: root.wrong ? Qt.alpha(Style.red, 0.55) : Style.popupBorder
      transformOrigin: Item.Top
      transform: Translate {
        id: shakeX
        y: root.shown ? 0 : -12
        Behavior on y { id: dropY; Menu.MenuAnim { exit: dropY.targetValue < 0 } }
      }

      ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
        spacing: 10

        RowLayout {
          Layout.fillWidth: true
          spacing: 14
          TouchIdOrb {
            size: 46
            view: root.touchView
            live: win.visible
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            RowLayout {
              Layout.fillWidth: true
              spacing: 6
              // The Claude mark (marks.js) in Claude's accent.
              Shape {
                visible: root.byClaude
                implicitWidth: 14
                implicitHeight: 14
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                  fillColor: Style.orange
                  strokeColor: "transparent"
                  scale: Qt.size(14 / 24, 14 / 24)
                  PathSvg { path: Marks.paths.claude.d }
                }
              }
              Text {
                Layout.fillWidth: true
                text: root.byClaude ? "Authorize Claude to run" : root.cmdline ? "Authorize running" : "Authentication required"
                elide: Text.ElideRight
                color: Style.menuInk
                font.family: Style.menuSans
                font.pixelSize: 13
                font.weight: Font.DemiBold
              }
            }
            // pkexec: the command; anything else: polkit's message (the action id says little).
            Text {
              Layout.fillWidth: true
              text: root.cmdline || (root.flow ? root.flow.message : "")
              textFormat: Text.PlainText
              elide: root.cmdline ? Text.ElideMiddle : Text.ElideRight
              color: Style.menuInkDeep
              font.family: root.cmdline ? Style.fontData : Style.menuSans
              font.pixelSize: 10
            }
            TouchIdLine {
              view: root.touchView
              live: win.visible
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          Rectangle {
            Layout.fillWidth: true
            implicitHeight: 32
            radius: height / 2
            color: Style.m3container
            border.width: root.wrong || field.activeFocus ? Style.focusRingWidth : 0
            border.color: root.wrong ? Style.red : Style.focusRing
            // Off until PAM asks for the password (Touch ID comes first).
            opacity: field.enabled ? 1 : 0.5
            Behavior on opacity { NumberAnimation { duration: Style.menuStateMs } }

            TextInput {
              id: field
              anchors.fill: parent
              anchors.leftMargin: 14
              anchors.rightMargin: 40   // the eye
              verticalAlignment: TextInput.AlignVCenter
              enabled: !!root.flow && root.flow.isResponseRequired
              echoMode: root.reveal || (root.flow && root.flow.responseVisible) ? TextInput.Normal : TextInput.Password
              color: Style.m3onSurface
              font.family: root.reveal ? Style.fontData : Style.menuSans   // shown: mono, like the Network pane's passphrase
              font.pixelSize: 13
              clip: true
              Keys.onReturnPressed: root.submit()
              Keys.onEnterPressed: root.submit()
              Keys.onPressed: event => {
                if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) { root.reveal = !root.reveal; event.accepted = true }
              }
              Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: !parent.text
                text: root.wrong ? "Wrong password" : (root.flow && root.flow.inputPrompt ? root.flow.inputPrompt.replace(/:\s*$/, "") : "Password")
                color: root.wrong ? Style.red : Style.m3onSurfaceVariant
                font.family: Style.menuSans   // not the shown password's mono
                font.pixelSize: parent.font.pixelSize
              }
            }
            // Show / hide the password: the Network pane's eye. Off with the pill while Touch ID goes first.
            Menu.MenuIconBtn {
              anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
              implicitWidth: 28
              implicitHeight: 28
              enabled: field.enabled
              icon: root.reveal ? "󰈉" : "󰈈"
              onClicked: { root.reveal = !root.reveal; field.forceActiveFocus() }
            }
          }
          Menu.MenuPill { label: "Cancel"; onClicked: if (root.flow) root.flow.cancelAuthenticationRequest() }
          Menu.MenuPill { icon: "󰄬"; label: "OK"; selected: true; onClicked: root.submit() }
        }

        // PAM's extra lines (lockout notices; its fingerprint hints only while the orb has nothing to say).
        Text {
          Layout.fillWidth: true
          visible: !!root.flow && root.flow.supplementaryMessage !== "" && root.touch.phase === "hidden"
          text: root.flow ? root.flow.supplementaryMessage : ""
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          color: root.flow && root.flow.supplementaryIsError ? Style.red : Style.m3onSurfaceVariant
          font.family: Style.menuSans
          font.pixelSize: 11
        }
      }
    }

    SequentialAnimation {
      id: shake
      NumberAnimation { target: shakeX; property: "x"; to: -8; duration: 45 }
      NumberAnimation { target: shakeX; property: "x"; to: 8; duration: 70 }
      NumberAnimation { target: shakeX; property: "x"; to: -5; duration: 60 }
      NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 50 }
    }
  }
}
