import QtQuick
import QtQuick.Layouts

// One floating group of bar modules.
Rectangle {
  default property alias content: row.data
  implicitWidth: row.implicitWidth + 12
  implicitHeight: Theme.barHeight
  radius: Theme.radius
  color: Theme.bg
  border.color: Theme.edge
  border.width: 1

  RowLayout {
    id: row
    anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
    spacing: 0
  }
}
