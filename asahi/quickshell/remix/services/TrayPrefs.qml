pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../modules/bar/components/tray_model.js" as Tray

// Pinned and hidden tray icons (SNI ids), one copy for every bar: a copy per bar overwrote the other screen's choice.
Singleton {
  id: root

  property var pinned: []
  property var hidden: []

  function save(next) {
    root.pinned = next.pinned
    root.hidden = next.hidden
    file.setText(JSON.stringify(next) + "\n")
  }
  function togglePin(id) { root.save(Tray.togglePin(root, id)) }
  function toggleHide(id) { root.save(Tray.toggleHide(root, id)) }

  FileView {
    id: file
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/asahi/tray.json"
    blockLoading: true
    printErrors: false
  }
  Component.onCompleted: {   // blockLoading: before the first bar draws
    const d = Tray.parseState(file.text())
    root.pinned = d.pinned
    root.hidden = d.hidden
  }
}
