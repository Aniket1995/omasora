import QtQuick
import qs.Commons
import qs.Commons as Commons

// Crisp macOS-style circular progress ring with rounded stroke cap, smooth
// eased value transitions, and a subtle spinning sweep for indeterminate stages.
Item {
  id: root

  property real value: 0              // 0.0 .. 1.0
  property bool indeterminate: false
  property color trackColor: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
  property color progressColor: Commons.Color.accent
  property real lineWidth: 2.5

  implicitWidth: Style.space(22)
  implicitHeight: Style.space(22)

  property real animatedValue: Math.max(0, Math.min(1, value))
  Behavior on animatedValue {
    NumberAnimation {
      duration: Style.duration(260)
      easing.type: Easing.OutCubic
    }
  }

  property real spinAngle: 0
  NumberAnimation on spinAngle {
    from: 0
    to: 360
    duration: 950
    loops: Animation.Infinite
    running: root.visible && root.indeterminate
  }

  onAnimatedValueChanged: canvas.requestPaint()
  onIndeterminateChanged: canvas.requestPaint()
  onSpinAngleChanged: if (indeterminate) canvas.requestPaint()
  onTrackColorChanged: canvas.requestPaint()
  onProgressColorChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Threaded

    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      const cx = width / 2
      const cy = height / 2
      const r = Math.max(1, Math.min(cx, cy) - root.lineWidth)

      // Background track circle.
      ctx.beginPath()
      ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
      ctx.strokeStyle = root.trackColor
      ctx.lineWidth = root.lineWidth
      ctx.stroke()

      // Foreground rounded progress arc.
      ctx.beginPath()
      if (root.indeterminate) {
        const start = (root.spinAngle - 90) * Math.PI / 180
        ctx.arc(cx, cy, r, start, start + Math.PI * 0.65, false)
      } else {
        const clamped = Math.max(0.02, Math.min(1.0, root.animatedValue))
        const start = -Math.PI / 2
        ctx.arc(cx, cy, r, start, start + Math.PI * 2 * clamped, false)
      }
      ctx.strokeStyle = root.progressColor
      ctx.lineWidth = root.lineWidth
      ctx.lineCap = "round"
      ctx.stroke()
    }
  }
}
