import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import Quickshell.Widgets

// Quick settings, dropped down from the bar's right island.
PanelWindow {
  id: panel
  required property var bar
  property bool open: false
  function toggle() { open = !open; }
  function glyph(cp) { return String.fromCodePoint(cp); }

  visible: open || card.opacity > 0
  WlrLayershell.namespace: "qs-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  anchors { top: true; right: true }
  margins { top: 8 + Theme.barHeight + 8; right: Theme.gap }
  implicitWidth: 380
  implicitHeight: card.implicitHeight
  color: "transparent"

  IpcHandler {
    target: "panel"
    function toggle(): void { panel.toggle(); }
  }

  // Clicking anywhere outside the panel or bar closes it.
  HyprlandFocusGrab {
    windows: [panel, panel.bar]
    active: panel.open
    onCleared: panel.open = false
  }

  onOpenChanged: if (open) status.refresh()

  // ── State not exposed by Quickshell services: polled while open ────
  QtObject {
    id: st
    property bool dnd
    property bool night
    property bool awake
    property int brightCur: -1
    property int brightMax: 100
    property real uptime
  }
  Process {
    id: status
    function refresh() { running = true; }
    command: ["sh", "-c", `
      makoctl mode | grep -qx do-not-disturb && echo dnd
      [ -e "$XDG_RUNTIME_DIR/nomos-nightlight" ] && echo night
      "$1" status | grep -q '"awake"' && echo awake
      echo "bright $(cat "$XDG_RUNTIME_DIR/nomos-brightness/target" 2>/dev/null)"
      echo "up $(cut -d' ' -f1 /proc/uptime)"
    `, "sh", Nomos.cmd.idle]
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = text.trim().split("\n");
        st.dnd = lines.includes("dnd");
        st.night = lines.includes("night");
        st.awake = lines.includes("awake");
        for (const l of lines) {
          const f = l.split(" ");
          if (f[0] === "bright" && f.length === 3 && !bright.dragging) {
            st.brightCur = Number(f[1]);
            st.brightMax = Number(f[2]) || 100;
          }
          if (f[0] === "up") st.uptime = Number(f[1]);
        }
      }
    }
  }
  Timer { interval: 4000; running: panel.open; repeat: true; onTriggered: status.refresh() }
  Timer { id: refreshSoon; interval: 350; onTriggered: { status.refresh(); panel.bar.refreshIdle(); } }

  function act(cmd, ...args) { Nomos.run(cmd, ...args); refreshSoon.restart(); }

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }

  Rectangle {
    id: card
    width: parent.width
    implicitHeight: col.implicitHeight + 28
    radius: 18
    color: Theme.bg
    border.color: Theme.edge
    border.width: 1
    opacity: panel.open ? 1 : 0
    transform: Translate { y: panel.open ? 0 : -10; Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
    Behavior on opacity { NumberAnimation { duration: 160 } }

    focus: panel.open
    Keys.onEscapePressed: panel.open = false

    ColumnLayout {
      id: col
      anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
      spacing: 12

      // Header: uptime and session actions.
      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        spacing: 2
        Text {
          Layout.leftMargin: 4
          Layout.fillWidth: true
          readonly property int mins: Math.floor(st.uptime / 60)
          text: "up " + (mins >= 1440 ? Math.floor(mins / 1440) + "d " : "") + (mins >= 60 ? Math.floor(mins % 1440 / 60) + "h " : "") + mins % 60 + "m"
          color: Theme.muted
          font.family: Theme.sans
          font.pixelSize: 13
          font.weight: Font.Medium
        }
        BarIcon { glyph: panel.glyph(0xF0493); tip: "Menu"; onClicked: { panel.open = false; Nomos.run(Nomos.cmd.menu); } }
        BarIcon { glyph: panel.glyph(0xF033E); tip: "Lock"; onClicked: { panel.open = false; Nomos.run(Nomos.cmd.lock); } }
        BarIcon { glyph: panel.glyph(0xF0425); color: Theme.crit; tip: "System"; onClicked: { panel.open = false; Nomos.run(Nomos.cmd.power); } }
      }

      // Volume + output.
      ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        RowLayout {
          Layout.fillWidth: true
          spacing: 10
          Slider {
            readonly property real vol: panel.sink?.audio?.volume ?? 0
            readonly property bool muted: panel.sink?.audio?.muted ?? false
            value: muted ? 0 : vol
            glyph: panel.glyph(muted ? 0xF075F : vol < 0.34 ? 0xF057F : vol < 0.67 ? 0xF0580 : 0xF057E)
            onMoved: v => { if (panel.sink?.audio) { panel.sink.audio.muted = false; panel.sink.audio.volume = v; } }
            onGlyphClicked: if (panel.sink?.audio) panel.sink.audio.muted = !muted
          }
          Text {
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
            text: Math.round((panel.sink?.audio?.volume ?? 0) * 100) + "%"
            color: Theme.muted
            font.family: Theme.sans
            font.pixelSize: 12
            font.features: { "tnum": 1 }
          }
        }
        // Output device; click cycles outputs.
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: 28
          radius: 9
          color: outMouse.containsMouse ? Theme.surface : "transparent"
          RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
            spacing: 8
            Text { text: panel.glyph(0xF04C3); color: Theme.muted; font.family: Theme.icons; font.pixelSize: 14 }
            Text {
              Layout.fillWidth: true
              text: panel.sink?.description || panel.sink?.nickname || "No output"
              elide: Text.ElideRight
              color: Theme.muted
              font.family: Theme.sans
              font.pixelSize: 12
            }
            Text { text: "Switch"; color: Theme.accent; font.family: Theme.sans; font.pixelSize: 12; visible: outMouse.containsMouse }
          }
          MouseArea {
            id: outMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Nomos.run(Nomos.cmd.audioSwitch)
          }
        }
      }

      // Brightness: nomos-brightness takes relative steps, so send the
      // difference from the last known level, throttled while dragging.
      RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Slider {
          id: bright
          property bool dragging: throttle.running
          property int pending: -1
          property int sent: st.brightCur
          ready: st.brightCur >= 0
          value: st.brightMax > 0 ? Math.max(st.brightCur, 0) / st.brightMax : 0
          glyph: panel.glyph(0xF00DF)
          onMoved: v => {
            pending = Math.round(v * st.brightMax);
            st.brightCur = pending;
            if (!throttle.running) throttle.start();
          }
          Timer {
            id: throttle
            interval: 120
            onTriggered: {
              const step = bright.pending - bright.sent;
              if (step !== 0) Nomos.run(Nomos.cmd.brightness, (step > 0 ? "+" : "") + step);
              bright.sent = bright.pending;
            }
          }
        }
        Text {
          Layout.preferredWidth: 38
          horizontalAlignment: Text.AlignRight
          text: st.brightCur >= 0 ? Math.round(st.brightCur / st.brightMax * 100) + "%" : "–"
          color: Theme.muted
          font.family: Theme.sans
          font.pixelSize: 12
          font.features: { "tnum": 1 }
        }
      }

      // Toggles.
      GridLayout {
        Layout.fillWidth: true
        columns: 2
        rowSpacing: 8
        columnSpacing: 8
        Tile {
          glyph: panel.glyph(st.dnd ? 0xF009B : 0xF009A)
          label: "Do not disturb"
          sub: st.dnd ? "On" : "Off"
          active: st.dnd
          onClicked: panel.act(Nomos.cmd.dnd)
        }
        Tile {
          glyph: panel.glyph(0xF0594)
          label: "Night light"
          sub: st.night ? "On" : "Off"
          active: st.night
          onClicked: panel.act(Nomos.cmd.nightlight, "toggle")
        }
        Tile {
          glyph: panel.glyph(0xF0176)
          label: "Stay awake"
          sub: st.awake ? "On" : "Off"
          active: st.awake
          onClicked: panel.act(Nomos.cmd.idle, "toggle")
        }
        Tile {
          readonly property bool muted: panel.source?.audio?.muted ?? true
          glyph: panel.glyph(muted ? 0xF036D : 0xF036C)
          label: "Microphone"
          sub: muted ? "Muted" : "Live"
          active: !muted
          onClicked: Nomos.run(Nomos.cmd.muteInput)
        }
      }

      // Media: the playing player, else the first one.
      Rectangle {
        id: media
        readonly property var tracks: Mpris.players.values.filter(p => p.trackTitle)
        readonly property var player: tracks.find(p => p.isPlaying) ?? tracks[0] ?? null
        visible: player !== null
        Layout.fillWidth: true
        implicitHeight: 92
        radius: 14
        color: Theme.surface

        Timer {
          interval: 1000
          running: panel.open && (media.player?.isPlaying ?? false)
          repeat: true
          onTriggered: media.player.positionChanged()
        }

        RowLayout {
          anchors { fill: parent; margins: 12 }
          spacing: 12
          ClippingRectangle {
            implicitWidth: 68
            implicitHeight: 68
            radius: 10
            color: Theme.raised
            Image {
              anchors.fill: parent
              source: media.player?.trackArtUrl ?? ""
              fillMode: Image.PreserveAspectCrop
              sourceSize: Qt.size(136, 136)
            }
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
              Layout.fillWidth: true
              text: media.player?.trackTitle || media.player?.identity || ""
              elide: Text.ElideRight
              color: Theme.fg
              font.family: Theme.sans
              font.pixelSize: 13
              font.weight: Font.DemiBold
            }
            Text {
              Layout.fillWidth: true
              text: media.player?.trackArtist ?? ""
              visible: text !== ""
              elide: Text.ElideRight
              color: Theme.muted
              font.family: Theme.sans
              font.pixelSize: 12
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.topMargin: 6
              implicitHeight: 3
              radius: 1.5
              color: Theme.raised
              visible: (media.player?.lengthSupported ?? false) && media.player.length > 0
              Rectangle {
                height: parent.height
                radius: 1.5
                color: Theme.accent
                width: parent.width * Math.min(1, (media.player?.position ?? 0) / Math.max(1, media.player?.length ?? 1))
              }
            }
            RowLayout {
              Layout.alignment: Qt.AlignHCenter
              Layout.preferredHeight: 28
              spacing: 4
              BarIcon { glyph: panel.glyph(0xF04AE); size: 16; visible: media.player?.canGoPrevious ?? false; onClicked: media.player.previous() }
              BarIcon { glyph: panel.glyph(media.player?.isPlaying ? 0xF03E4 : 0xF040A); size: 18; onClicked: media.player.togglePlaying() }
              BarIcon { glyph: panel.glyph(0xF04AD); size: 16; visible: media.player?.canGoNext ?? false; onClicked: media.player.next() }
            }
          }
        }
      }
    }
  }
}
