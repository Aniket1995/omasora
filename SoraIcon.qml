import QtQuick
import qs.Commons
import qs.Commons as Commons

// Signature minimal bar icon for Wallreel (Oma-Sora):
// Static rounded sky-frame with a rising sun and soft horizon wave when idle;
// smoothly animates like a live wallpaper whenever the panel is open or busy
// (stops completely when idle so it uses zero background CPU).
Item {
  id: root

  property bool animating: false
  property color ink: Commons.Color.foreground
  property color accent: Commons.Color.accent

  implicitWidth: Style.bar.iconCanvas
  implicitHeight: Style.bar.iconCanvas

  property real phase: 0.0
  property real activeMix: animating ? 1.0 : 0.0

  Behavior on activeMix {
    NumberAnimation {
      duration: Style.duration(220)
      easing.type: Easing.OutCubic
    }
  }

  NumberAnimation on phase {
    from: 0
    to: Math.PI * 2
    duration: 2800
    loops: Animation.Infinite
    running: root.animating && Style.duration(100) > 0
  }

  onPhaseChanged: canvas.requestPaint()
  onActiveMixChanged: canvas.requestPaint()
  onInkChanged: canvas.requestPaint()
  onAccentChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Threaded

    function roundedRect(ctx, x, y, w, h, r) {
      ctx.beginPath()
      ctx.moveTo(x + r, y)
      ctx.lineTo(x + w - r, y)
      ctx.quadraticCurveTo(x + w, y, x + w, y + r)
      ctx.lineTo(x + w, y + h - r)
      ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h)
      ctx.lineTo(x + r, y + h)
      ctx.quadraticCurveTo(x, y + h, x, y + h - r)
      ctx.lineTo(x, y + r)
      ctx.quadraticCurveTo(x, y, x + r, y)
      ctx.closePath()
    }

    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      const s = Math.min(width, height)
      const ox = (width - s) / 2
      const oy = (height - s) / 2
      const strokeW = Math.max(1.25, s * 0.088)
      const fw = s * 0.88
      const fh = s * 0.68
      const fx = ox + (s - fw) / 2
      const fy = oy + (s - fh) / 2
      const rad = s * 0.16

      const frameColor = root.activeMix > 0.35 ? root.accent : root.ink
      const waveOffset = Math.sin(root.phase) * (s * 0.10) * root.activeMix
      const sunLift = (1.0 - Math.cos(root.phase)) * 0.5 * (s * 0.08) * root.activeMix

      // Clip interior so drifting sky/wave motion stays strictly inside the frame.
      ctx.save()
      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.clip()

      // Soft tinted sky wash when active.
      if (root.activeMix > 0.01) {
        ctx.fillStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16 * root.activeMix)
        ctx.fillRect(fx, fy, fw, fh)
      }

      // Drifting sun / moon orb.
      const sunX = fx + fw * 0.30 + Math.sin(root.phase) * (s * 0.04) * root.activeMix
      const sunY = fy + fh * 0.34 - sunLift * 0.35
      const sunR = Math.max(1.3, s * 0.095)
      ctx.beginPath()
      ctx.arc(sunX, sunY, sunR, 0, Math.PI * 2, false)
      ctx.fillStyle = root.activeMix > 0.2 ? root.accent : root.ink
      ctx.fill()

      // Back horizon hill / cloud ridge (subtle parallax).
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      ctx.lineTo(fx - 2, fy + fh * 0.68)
      ctx.bezierCurveTo(
        fx + fw * 0.28 + waveOffset * 0.7, fy + fh * 0.44 - sunLift * 0.4,
        fx + fw * 0.65 - waveOffset * 0.6, fy + fh * 0.80,
        fx + fw + 2, fy + fh * 0.56
      )
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.34 + 0.16 * root.activeMix)
      ctx.fill()

      // Front horizon wave (crisp flowing stroke/fill).
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      ctx.lineTo(fx - 2, fy + fh * 0.78)
      ctx.bezierCurveTo(
        fx + fw * 0.35 - waveOffset, fy + fh * 0.90,
        fx + fw * 0.68 + waveOffset, fy + fh * 0.48 + sunLift * 0.25,
        fx + fw + 2, fy + fh * 0.72
      )
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.72)
      ctx.fill()

      ctx.restore()

      // Outer rounded screen frame.
      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.strokeStyle = frameColor
      ctx.lineWidth = strokeW
      ctx.stroke()
    }
  }
}
