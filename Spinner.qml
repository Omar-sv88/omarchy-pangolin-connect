import QtQuick
import QtQuick.Shapes
import qs.Commons

// A faint full ring with a brighter arc going round it.
Item {
  id: root

  property real size: 18
  property color color: "white"
  property bool running: false
  readonly property real line: Math.max(2, Math.round(size / 8))

  implicitWidth: size
  implicitHeight: size

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: Qt.alpha(root.color, 0.2)
      strokeWidth: root.line
      fillColor: "transparent"
      PathAngleArc {
        centerX: root.size / 2; centerY: root.size / 2
        radiusX: (root.size - root.line) / 2; radiusY: radiusX
        startAngle: 0; sweepAngle: 360
      }
    }

    ShapePath {
      strokeColor: root.color
      strokeWidth: root.line
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: root.size / 2; centerY: root.size / 2
        radiusX: (root.size - root.line) / 2; radiusY: radiusX
        startAngle: -90; sweepAngle: 100
      }
    }

    RotationAnimator on rotation {
      running: root.running && Style.duration(900) > 0
      from: 0
      to: 360
      duration: Style.duration(900)
      loops: Animation.Infinite
    }
  }
}
