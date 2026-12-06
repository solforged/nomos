import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Widgets

PanelWindow {
  id: bar
  WlrLayershell.namespace: "qs-bar"
  anchors { top: true; left: true; right: true }
  margins { top: 8; left: Theme.gap; right: Theme.gap }
  implicitHeight: Theme.barHeight
  color: "transparent"

  signal panelRequested()
  property bool panelOpen: false
  function refreshIdle() { idleRefresh.restart(); }

  function glyph(cp) { return String.fromCodePoint(cp); }
  function focusWorkspace(ws) {
    Hyprland.dispatch(`hl.dsp.focus({ workspace = ${JSON.stringify(ws)} })`);
  }

  // Driven by the "Top bar" menu entry and nomos-idle.
  IpcHandler {
    target: "bar"
    function toggle(): void { bar.visible = !bar.visible; }
    function refreshIdle(): void { bar.refreshIdle(); }
  }

  // ── Left: menu, workspaces, focused window ──────────────────────────
  Island {
    anchors { left: parent.left; verticalCenter: parent.verticalCenter }

    BarIcon {
      glyph: bar.glyph(0xF313)
      color: Theme.accent
      size: 16
      tip: "Menu (SUPER + space)"
      onClicked: Nomos.run(Nomos.cmd.menu)
    }

    Row {
      id: workspaces
      Layout.leftMargin: 6
      Layout.rightMargin: 6
      Layout.alignment: Qt.AlignVCenter
      spacing: 6

      // Always show 1-5, plus any other numbered workspace that exists.
      readonly property var ids: {
        const s = new Set([1, 2, 3, 4, 5]);
        for (const w of Hyprland.workspaces.values) if (w.id > 0) s.add(w.id);
        return [...s].sort((a, b) => a - b);
      }

      Repeater {
        model: workspaces.ids
        Item {
          id: ws
          required property int modelData
          readonly property var info: Hyprland.workspaces.values.find(w => w.id === modelData)
          readonly property bool focused: Hyprland.focusedWorkspace?.id === modelData
          readonly property bool occupied: (info?.toplevels.values.length ?? 0) > 0
          width: dot.width
          height: 18

          Rectangle {
            id: dot
            anchors.verticalCenter: parent.verticalCenter
            width: ws.focused ? 22 : 9
            height: 9
            radius: 4.5
            color: ws.focused ? Theme.accent
                 : ws.info?.urgent ? Theme.crit
                 : ws.occupied ? Theme.muted : "transparent"
            border.width: ws.occupied || ws.focused ? 0 : 1.5
            border.color: Theme.dim
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 150 } }
          }
          MouseArea {
            anchors { fill: parent; margins: -3 }
            onClicked: bar.focusWorkspace(ws.modelData)
          }
        }
      }

      WheelHandler {
        onWheel: e => bar.focusWorkspace(e.angleDelta.y < 0 ? "m+1" : "m-1")
      }
    }

    Text {
      readonly property var win: Hyprland.activeToplevel
      readonly property bool here: win && win.workspace?.id === Hyprland.focusedWorkspace?.id
      visible: here && text !== ""
      text: here ? win.title : ""
      Layout.maximumWidth: 520
      Layout.leftMargin: 6
      Layout.rightMargin: 8
      elide: Text.ElideRight
      color: Theme.muted
      font.family: Theme.sans
      font.pixelSize: 13
      font.weight: Font.Medium
    }
  }

  // ── Centre: clock ───────────────────────────────────────────────────
  Island {
    id: centre
    anchors.centerIn: parent

    SystemClock { id: clock; precision: SystemClock.Minutes }

    Text {
      id: time
      Layout.leftMargin: 10
      Layout.rightMargin: 10
      text: Qt.formatDateTime(clock.date, "ddd d MMM  ·  HH:mm")
      color: Theme.fg
      font.family: Theme.sans
      font.pixelSize: 13
      font.weight: Font.DemiBold
      HoverHandler { id: clockHover }
      Tip { target: centre; text: Qt.formatDateTime(clock.date, "dddd d MMMM yyyy"); hovered: clockHover.hovered }
    }
  }

  // ── Right: status ───────────────────────────────────────────────────
  Island {
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }

    // Stay-awake indicator, only shown while idle is inhibited.
    BarIcon {
      id: idle
      property var status: ({})
      visible: status.class === "awake"
      glyph: status.text ?? ""
      color: Theme.warn
      tip: "Staying awake (SUPER + CTRL + I)"
      onClicked: { Nomos.run(Nomos.cmd.idle, "toggle"); idleRefresh.start(); }

      Process {
        id: idleProc
        command: [Nomos.cmd.idle, "status"]
        stdout: StdioCollector {
          onStreamFinished: { try { idle.status = JSON.parse(text); } catch (e) {} }
        }
      }
      Timer { interval: 10000; repeat: true; triggeredOnStart: true; onTriggered: idleProc.running = true }
      Timer { id: idleRefresh; interval: 300; onTriggered: idleProc.running = true }
    }

    BarIcon {
      readonly property var sink: Pipewire.defaultAudioSink
      readonly property real vol: sink?.audio?.volume ?? 0
      readonly property bool muted: sink?.audio?.muted ?? false
      PwObjectTracker { objects: [Pipewire.defaultAudioSink] }

      glyph: bar.glyph(muted ? 0xF075F : vol < 0.34 ? 0xF057F : vol < 0.67 ? 0xF0580 : 0xF057E)
      color: muted ? Theme.dim : Theme.fg
      tip: muted ? "Muted" : `Volume ${Math.round(vol * 100)}% · ${sink?.description ?? ""}`
      onClicked: b => Nomos.run(b === Qt.MiddleButton ? Nomos.cmd.audioSwitch
                               : b === Qt.RightButton ? Nomos.cmd.muteOutput : Nomos.cmd.mixer)
      onScrolled: d => { if (sink?.audio) sink.audio.volume = Math.max(0, Math.min(1, vol + (d > 0 ? 0.05 : -0.05))); }
    }

    BarIcon {
      readonly property var dev: Networking.devices.values.find(d => d.connected) ?? null
      readonly property var wifi: dev?.type === DeviceType.Wifi
        ? dev.networks.values.find(n => n.connected) : null
      readonly property int strength: Math.round((wifi?.signalStrength ?? 0) * 4)

      glyph: !dev ? bar.glyph(0xF092E)
           : dev.type === DeviceType.Wired ? bar.glyph(0xF0200)
           : bar.glyph([0xF092F, 0xF091F, 0xF0922, 0xF0925, 0xF0928][Math.max(0, Math.min(4, strength))])
      color: dev ? Theme.fg : Theme.dim
      tip: !dev ? "Offline" : wifi ? `${wifi.name} (${Math.round(wifi.signalStrength * 100)}%)` : `Wired · ${dev.name}`
      onClicked: Nomos.run(Nomos.cmd.network)
    }

    // CPU and memory from /proc every 3 s.
    BarIcon {
      id: cpu
      property real usage: 0
      property var last: null
      glyph: bar.glyph(0xF0EE0)
      color: usage >= 90 ? Theme.crit : usage >= 70 ? Theme.warn : Theme.fg
      tip: `CPU ${Math.round(usage)}%`
      onClicked: Nomos.run(Nomos.cmd.monitor)
    }
    BarIcon {
      id: mem
      property real used: 0
      property real total: 1
      readonly property real pct: used / total * 100
      glyph: bar.glyph(0xF035B)
      color: pct >= 90 ? Theme.crit : pct >= 70 ? Theme.warn : Theme.fg
      tip: `Memory ${(used / 1048576).toFixed(1)} / ${(total / 1048576).toFixed(1)} GiB (${Math.round(pct)}%)`
      onClicked: Nomos.run(Nomos.cmd.monitor)
    }
    Process {
      id: stats
      command: ["sh", "-c", "head -1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
      stdout: StdioCollector {
        onStreamFinished: {
          const lines = text.trim().split("\n");
          const t = lines[0].split(/\s+/).slice(1).map(Number);
          const idleT = t[3] + t[4], sum = t.reduce((a, b) => a + b, 0);
          if (cpu.last) cpu.usage = 100 * (1 - (idleT - cpu.last.idle) / Math.max(1, sum - cpu.last.sum));
          cpu.last = { idle: idleT, sum: sum };
          const kb = l => Number(l.split(/\s+/)[1]);
          mem.total = kb(lines[1]);
          mem.used = mem.total - kb(lines[2]);
        }
      }
    }
    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: stats.running = true }

    // Tray
    Repeater {
      model: SystemTray.items.values
      Item {
        id: trayItem
        required property var modelData
        Layout.fillHeight: true
        implicitWidth: 30
        Rectangle {
          anchors { fill: parent; topMargin: 4; bottomMargin: 4 }
          radius: 9
          color: Theme.accent
          opacity: trayMouse.containsMouse ? 0.14 : 0
        }
        IconImage {
          anchors.centerIn: parent
          implicitSize: 16
          source: trayItem.modelData.icon
        }
        MouseArea {
          id: trayMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
          onClicked: e => {
            const item = trayItem.modelData;
            if (e.button === Qt.MiddleButton) return item.secondaryActivate();
            if (e.button === Qt.RightButton || item.onlyMenu) {
              if (!item.hasMenu) return;
              const p = trayItem.mapToItem(bar.contentItem, 0, trayItem.height + 6);
              return item.display(bar, p.x, p.y);
            }
            item.activate();
          }
        }
        Tip { target: trayItem; text: trayItem.modelData.tooltipTitle || trayItem.modelData.title; hovered: trayMouse.containsMouse }
      }
    }

    BarIcon {
      glyph: bar.glyph(0xF1DE)
      color: bar.panelOpen ? Theme.accent : Theme.fg
      tip: "Quick settings"
      onClicked: bar.panelRequested()
    }
  }
}
