import QtQuick
import QtQuick.Layouts

// Quick-settings toggle tile.
Rectangle {
  id: t
  property string glyph
  property string label
  property string sub
  property bool active: false
  signal clicked()

  Layout.fillWidth: true
  implicitHeight: 54
  radius: 14
  color: active ? Qt.alpha(Theme.accent, mouse.containsMouse ? 0.30 : 0.22)
       : mouse.containsMouse ? Theme.raised : Theme.surface
  border.width: 1
  border.color: active ? Qt.alpha(Theme.accent, 0.6) : "transparent"
  Behavior on color { ColorAnimation { duration: 140 } }

  RowLayout {
    anchors { fill: parent; leftMargin: 14; rightMargin: 12 }
    spacing: 12
    Text {
      text: t.glyph
      color: t.active ? Theme.accent : Theme.fg
      font.family: Theme.icons
      font.pixelSize: 18
    }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 0
      Text {
        Layout.fillWidth: true
        text: t.label
        elide: Text.ElideRight
        color: Theme.fg
        font.family: Theme.sans
        font.pixelSize: 13
        font.weight: Font.DemiBold
      }
      Text {
        Layout.fillWidth: true
        visible: text !== ""
        text: t.sub
        elide: Text.ElideRight
        color: Theme.muted
        font.family: Theme.sans
        font.pixelSize: 11
      }
    }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: t.clicked()
  }
}
