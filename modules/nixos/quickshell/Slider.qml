import QtQuick
import QtQuick.Layouts

// Pill slider with a clickable glyph at its start. Emits moved(0..1).
Item {
  id: s
  property real value: 0
  property string glyph
  property bool ready: true
  signal moved(real value)
  signal glyphClicked()

  Layout.fillWidth: true
  implicitHeight: 34

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: Theme.surface

    Rectangle {
      height: parent.height
      width: Math.max(height, track.width * Math.max(0, Math.min(1, s.value)))
      radius: height / 2
      color: Theme.accent
      opacity: s.ready ? 1 : 0.35
      Behavior on width { enabled: !drag.pressed; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }
  }

  MouseArea {
    id: drag
    anchors.fill: parent
    enabled: s.ready
    cursorShape: Qt.PointingHandCursor
    function set(x) { s.moved(Math.max(0, Math.min(1, x / width))); }
    onPressed: e => set(e.x)
    onPositionChanged: e => { if (pressed) set(e.x); }
    onWheel: e => s.moved(Math.max(0, Math.min(1, s.value + (e.angleDelta.y > 0 ? 0.05 : -0.05))))
  }

  // Glyph sits above the drag area so clicking it doesn't move the slider.
  MouseArea {
    width: 38
    height: parent.height
    cursorShape: Qt.PointingHandCursor
    onClicked: s.glyphClicked()
    Text {
      anchors.centerIn: parent
      text: s.glyph
      color: Theme.solid
      font.family: Theme.icons
      font.pixelSize: 16
    }
  }
}
