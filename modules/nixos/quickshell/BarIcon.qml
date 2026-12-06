import QtQuick
import QtQuick.Layouts

// A glyph button: hover highlight, tooltip, left/middle/right click and wheel.
Item {
  id: root
  property string glyph
  property color color: Theme.fg
  property string tip
  property int size: 15
  signal clicked(int button)
  signal scrolled(int delta)

  Layout.fillHeight: true
  implicitWidth: label.implicitWidth + 18

  Rectangle {
    anchors { fill: parent; topMargin: 4; bottomMargin: 4 }
    radius: 9
    color: Theme.accent
    opacity: mouse.containsMouse ? 0.14 : 0
    Behavior on opacity { NumberAnimation { duration: 120 } }
  }
  Text {
    id: label
    anchors.centerIn: parent
    text: root.glyph
    color: root.color
    font.family: Theme.icons
    font.pixelSize: root.size
    Behavior on color { ColorAnimation { duration: 200 } }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    onClicked: e => root.clicked(e.button)
    onWheel: e => root.scrolled(e.angleDelta.y)
  }
  Tip { target: root; text: root.tip; hovered: mouse.containsMouse }
}
