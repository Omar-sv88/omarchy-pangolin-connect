import QtQuick
import QtQuick.Effects

// The Pangolin mark as a white silhouette, tinted with the theme's color.
Item {
  id: root

  property real iconSize: 16
  property color color: "white"

  implicitWidth: iconSize
  implicitHeight: iconSize
  width: iconSize
  height: iconSize

  Image {
    id: mark
    anchors.fill: parent
    source: Qt.resolvedUrl("pangolin.png")
    sourceSize: Qt.size(128, 128)
    fillMode: Image.PreserveAspectFit
    mipmap: true
    visible: false
  }

  MultiEffect {
    anchors.fill: parent
    source: mark
    colorization: 1.0
    colorizationColor: root.color
  }
}
