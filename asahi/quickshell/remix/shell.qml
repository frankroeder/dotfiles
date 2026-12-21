import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

import "modules/bar"
import "modules/bar/BarModel.js" as BarModel
import "modules/launcher" as Launcher
import "modules/system" as System
import "modules/wallpaper"
import "modules/writing" as Writing
import "services" as Services

ShellRoot {
  id: shell

  property bool calendarOpen: false
  // Launcher is the topmost layer: bar popups close so none float over it or hold Esc.
  readonly property bool launcherOpen: launcherLoader.item ? launcherLoader.item.shouldShow : false
  onLauncherOpenChanged: if (launcherOpen) {
    shell.calendarOpen = false
    // Its focus grab would keep the launcher's keyboard input.
    notifCenter.historyVisible = false
    appGrid.shown = false
  }
  // Low battery or Low Power (Style.reduceMotion): Hyprland's blur, animations and inactive translucency go off too
  // (asahi-compositor-saver; measured nested with a redrawing window: −1.3–1.7 W, idle no change). The start runs
  // the current state once: a saver left on by a restart is turned off.
  readonly property bool compositorSaver: Style.reduceMotion
  function runCompositorSaver() {
    Quickshell.execDetached([Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-compositor-saver", shell.compositorSaver ? "on" : "off"])
  }
  onCompositorSaverChanged: shell.runCompositorSaver()
  Component.onCompleted: {
    shell.runCompositorSaver()
    osd.mode("dnd", notifCenter.dndEnabled, "", "", "")   // the DND card's baseline (a saved "off" never changes)
  }
  // Calendar and notification sheet are one-at-a-time.
  onCalendarOpenChanged: if (calendarOpen) notifCenter.historyVisible = false
  Connections {
    target: notifCenter
    function onHistoryVisibleChanged() { if (notifCenter.historyVisible) shell.calendarOpen = false }
    function onDndEnabledChanged() {
      const on = notifCenter.dndEnabled
      osd.mode("dnd", on, on ? "󰂛" : "󰂚", "Do not disturb", !on ? "Off" : notifCenter.dndUntilText ? "until " + notifCenter.dndUntilText : "On")
    }
  }

  System.Osd { id: osd; quietVolume: shell.launcherOpen }
  System.NowPlayingCard { suppressed: shell.launcherOpen; notices: notifCenter }
  System.DimOverlay {}
  System.NotificationCenter { id: notifCenter; touchIdPrompt: touchIdCard }   // not `touchIdPrompt: touchIdPrompt` (self-binds to null)
  // sudo / passkey / ssh-key Touch ID requests without a prompt of their own (lock + polkit draw theirs).
  System.TouchIdPrompt { id: touchIdCard }
  System.PkgManager { id: pkgManager }
  // Low / critical battery cards from UPower signals (replaced the asahi-battery-alertd 30 s loop).
  System.BatteryAlerts {}
  // Answers polkit (GUI admin prompts, pkexec); nothing did before.
  System.PolkitAgent { touchId: touchIdCard }
  // A plugged-in display: Extend / Mirror / Laptop only / External only, remembered per screen (asahi-hdmi pings it).
  System.DisplayPrompt {}
  // Reboot / power-off: asahi-session fades every screen to the boot logo (`qs ipc call shutdown fade`).
  System.ShutdownCover {}
  // Capture keys pick here first (asahi-capture-region → asahi-region-pick; slurp is the fallback).
  System.RegionPicker {}

  // Bound in hypr/conf.d/bindings.lua as hl.dsp.global("quickshell:recorder-panel").
  GlobalShortcut {
    appid: "quickshell"
    name: "recorder-panel"
    description: "Toggle screen recorder panel"
    onPressed: shell.recPanelRequested()
  }

  IpcHandler {
    target: "recording"
    function refresh(): void { Services.Recorder.refresh() }
    function panel(): void { shell.recPanelRequested() }
    function toggle(): void { shell.recPanelRequested() }
  }

  // `qs ipc call media panel` / Super+Alt+R: the media / recorder popup on the focused screen's bar
  // (BarHost.requestPanel). Signals, not counters: a bar created later (display plug) replayed a counter.
  signal mediaPanelRequested()
  signal recPanelRequested()
  IpcHandler {
    target: "media"
    function panel(): void { shell.mediaPanelRequested() }
  }
  // Keys are hl.dsp.global("quickshell:<name>") (bindings.lua): no qs client per press. IPC stays for scripts.
  GlobalShortcut {
    appid: "quickshell"
    name: "media-panel"
    description: "Toggle the media panel"
    onPressed: shell.mediaPanelRequested()
  }

  IpcHandler {
    target: "calendar"
    function toggle(): void {
      shell.calendarOpen = !shell.calendarOpen
    }
  }
  GlobalShortcut {
    appid: "quickshell"
    name: "calendar-toggle"
    description: "Toggle the calendar"
    onPressed: shell.calendarOpen = !shell.calendarOpen
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData

      anchors.top: true
      anchors.left: true
      anchors.right: true
      implicitHeight: barContent.notchFloor
      exclusiveZone: barContent.notchFloor
      color: "transparent"
      surfaceFormat.opaque: false

      WlrLayershell.namespace: "asahi-bar"
      WlrLayershell.layer: WlrLayer.Top

      BarHost {
        id: barContent
        anchors.fill: parent
        barScreen: modelData
        notificationCenter: notifCenter
        calendarOpen: shell.calendarOpen
        launcherOpen: shell.launcherOpen || appGrid.shown   // either closes this bar's popup
        onCalendarToggle: shell.calendarOpen = !shell.calendarOpen
        onQuickRequested: key => {
          if (key === "updates") { pkgManager.toggle(2); return }
          const l = launcherLoader.item
          if (l && l.openQuick) l.openQuick(key)
        }
        Connections {
          target: shell
          function onMediaPanelRequested() { barContent.requestPanel("media") }
          function onRecPanelRequested() { barContent.requestPanel("rec") }
        }
      }
    }
  }

  // Short mist under a clear bar when neither ink holds the strip. Bottom layer, so it tints the
  // painting and not the windows. Stays mapped: fading it in does not wait on a layer remap.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: mistWin
      required property var modelData
      screen: modelData
      readonly property int thickness: BarModel.barStripHeight(
        Services.BarData.appleSiliconHost, modelData.name, modelData.width, modelData.height, Style.barHeight)
      readonly property int depth: Math.round(thickness * 1.5)
      property real level: Services.BarInk.mist ? 1 : 0
      Behavior on level {
        enabled: Services.BarInk.animate
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
      }

      color: "transparent"
      surfaceFormat.opaque: false
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      focusable: false
      mask: Region {}
      WlrLayershell.namespace: "asahi-bar-mist"
      WlrLayershell.layer: WlrLayer.Bottom
      anchors { top: true; left: true; right: true }
      implicitHeight: depth

      Rectangle {
        anchors.fill: parent
        visible: mistWin.level > 0
        opacity: mistWin.level
        gradient: Gradient {
          orientation: Gradient.Vertical
          GradientStop { position: 0.00; color: Qt.alpha(Style.barStripBg, 0.62) }
          GradientStop { position: 0.14; color: Qt.alpha(Style.barStripBg, 0.61) }
          GradientStop { position: 0.28; color: Qt.alpha(Style.barStripBg, 0.54) }
          GradientStop { position: 0.42; color: Qt.alpha(Style.barStripBg, 0.40) }
          GradientStop { position: 0.58; color: Qt.alpha(Style.barStripBg, 0.24) }
          GradientStop { position: 0.72; color: Qt.alpha(Style.barStripBg, 0.10) }
          GradientStop { position: 0.86; color: Qt.alpha(Style.barStripBg, 0.02) }
          GradientStop { position: 1.00; color: Qt.alpha(Style.barStripBg, 0.00) }
        }
      }
    }
  }

  Loader {
    id: launcherLoader
    source: "modules/launcher/LauncherWindow.qml"
    active: true
    onLoaded: {
      item.osd = osd
      item.writingTools = writingTools
      item.notificationCenter = notifCenter
    }
  }

  IpcHandler {
    target: "launcher"
    function toggle() {
      const l = launcherLoader.item
      if (!l) return
      if (l.shouldShow) {
        if (l.closeLauncher) l.closeLauncher()
        else l.shouldShow = false
      } else {
        if (l.openLauncher) l.openLauncher()
        else l.shouldShow = true
      }
    }
    function files(query: string) {
      const l = launcherLoader.item
      if (l && l.openFileSearch) l.openFileSearch(query || "")
    }
    function openCategory(cat: string) {
      const l = launcherLoader.item
      if (!l) return
      if (l.openCategory) l.openCategory(cat || "")
      else if (l.openLauncher) l.openLauncher()
    }
    function quick(key: string) {
      const l = launcherLoader.item
      if (!l) return
      if (l.openQuick) l.openQuick(key || "hub")
    }
    function backupAt(path: string) {   // Thunar › "Browse backups of this" (asahi/Thunar/uca.xml)
      const l = launcherLoader.item
      if (l && l.openBackupAt) l.openBackupAt(path || "")
    }
    function vpnSignIn(uuid: string) {   // the "VPN dropped" card's Reconnect on an OpenConnect profile
      const l = launcherLoader.item
      if (l && l.openVpnSignIn) l.openVpnSignIn(uuid || "")
    }
    function apps() {   // Launchpad grid (Super+Alt+Space)
      if (!appGrid.shown) {   // like the launcher: a sheet's focus grab would keep the grid's keys
        shell.calendarOpen = false
        notifCenter.historyVisible = false
      }
      appGrid.toggle()
    }
  }

  Launcher.AppGrid { id: appGrid; launcher: launcherLoader.item }
  WallpaperManager {}
  WallpaperIntro {}
  Writing.WritingTools { id: writingTools }
}
