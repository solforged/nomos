import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Scope {
  // Pins without an installed desktop entry are skipped.
  readonly property var pinned: {
    DesktopEntries.applications.values;
    return Nomos.pinned.filter(id => DesktopEntries.byId(id) != null);
  }

  // Toplevels grouped by lowercase app id.
  readonly property var running: {
    const m = {};
    for (const t of ToplevelManager.toplevels.values) {
      const k = (t.appId || "").toLowerCase();
      (m[k] = m[k] || []).push(t);
    }
    return m;
  }

  // Pinned apps first, then anything running that isn't pinned.
  readonly property var items: {
    const ids = pinned.slice();
    const seen = new Set(ids.map(i => i.toLowerCase()));
    for (const t of ToplevelManager.toplevels.values) {
      const k = (t.appId || "").toLowerCase();
      if (k && !seen.has(k)) { seen.add(k); ids.push(t.appId); }
    }
    return ids;
  }

  function entryFor(id) {
    return DesktopEntries.byId(id) ?? DesktopEntries.heuristicLookup(id);
  }

  PanelWindow {
    id: win
    WlrLayershell.namespace: "qs-dock"
    WlrLayershell.layer: WlrLayer.Top
    exclusionMode: ExclusionMode.Ignore
    anchors.bottom: true
    implicitWidth: dock.width + 40
    implicitHeight: dock.height + 30
    color: "transparent"

    // Hidden: only a thin strip at the bottom edge takes input.
    mask: Region { item: win.shown ? shownArea : hotzone }
    property bool shown: hover.hovered || hideDelay.running

    Item {
      id: shownArea
      anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
      width: dock.width
      height: dock.height + 12
    }

    Item {
      id: hotzone
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
      height: 3
    }

    HoverHandler {
      id: hover
      onHoveredChanged: if (!hovered) hideDelay.restart()
    }
    Timer { id: hideDelay; interval: 400 }

    Rectangle {
      id: dock
      anchors.horizontalCenter: parent.horizontalCenter
      y: win.shown ? parent.height - height - 12 : parent.height + 4
      Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
      width: row.implicitWidth + 20
      height: row.implicitHeight + 16
      radius: 18
      color: Theme.bg
      border.color: Theme.edge
      border.width: 1

      RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6

        // Launcher: a crisp 3x3 dot grid drawn in QML.
        DockButton {
          onClicked: Nomos.run(Nomos.cmd.launcher)
          Grid {
            anchors.centerIn: parent
            columns: 3; spacing: 6
            Repeater {
              model: 9
              Rectangle { width: 6; height: 6; radius: 3; color: Theme.fg }
            }
          }
        }

        Rectangle { width: 1; Layout.fillHeight: true; Layout.margins: 8; color: Theme.edge }

        Repeater {
          model: items
          DockButton {
            required property string modelData
            readonly property var entry: { DesktopEntries.applications.values; return entryFor(modelData); }
            readonly property var wins: running[modelData.toLowerCase()] ?? []
            readonly property bool focused: wins.some(w => w.activated)

            onClicked: {
              if (wins.length === 0) {
                // Launch through uwsm so the app gets its own systemd scope.
                if (entry) Quickshell.execDetached(["uwsm", "app", "--", entry.id + ".desktop"]);
                return;
              }
              // Cycle through this app's windows.
              const i = wins.findIndex(w => w.activated);
              wins[(i + 1) % wins.length].activate();
            }

            IconImage {
              anchors.centerIn: parent
              implicitSize: 44
              source: Quickshell.iconPath(entry?.icon ?? modelData, "application-x-executable")
            }

            Row {
              anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: -4 }
              spacing: 3
              Repeater {
                model: Math.min(wins.length, 3)
                Rectangle {
                  width: focused ? 10 : 4; height: 4; radius: 2
                  color: focused ? Theme.accent : Theme.dim
                  Behavior on width { NumberAnimation { duration: 150 } }
                }
              }
            }
          }
        }
      }
    }
  }

  component DockButton: Item {
    id: btn
    signal clicked()
    implicitWidth: 56
    implicitHeight: 56
    Rectangle {
      anchors.fill: parent
      radius: 12
      color: Theme.accent
      opacity: mouse.containsMouse ? 0.16 : 0
      Behavior on opacity { NumberAnimation { duration: 120 } }
    }
    scale: mouse.pressed ? 0.92 : 1
    Behavior on scale { NumberAnimation { duration: 90 } }
    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      onClicked: btn.clicked()
    }
  }
}
