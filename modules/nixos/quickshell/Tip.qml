import QtQuick
import Quickshell

// Hover tooltip shown below its target after a short delay.
PopupWindow {
  id: tip
  required property Item target
  property string text
  property bool hovered: false

  anchor.item: target
  anchor.rect.width: target.width
  anchor.rect.height: target.height + 10
  anchor.edges: Edges.Bottom
  anchor.gravity: Edges.Bottom
  visible: delay.armed && hovered && text !== ""
  implicitWidth: label.implicitWidth + 20
  implicitHeight: label.implicitHeight + 12
  color: "transparent"

  onHoveredChanged: if (hovered) delay.restart(); else delay.armed = false
  Timer {
    id: delay
    property bool armed: false
    interval: 450
    onTriggered: armed = true
  }

  Rectangle {
    anchors.fill: parent
    radius: 8
    color: Theme.solid
    border.color: Theme.edge
    Text {
      id: label
      anchors.centerIn: parent
      text: tip.text
      color: Theme.fg
      font.family: Theme.sans
      font.pixelSize: 12
    }
  }
}
