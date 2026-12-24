import QtQuick
import qs.Commons
import qs.Commons as Commons

// Signature minimal sky-frame icon for Wallreel (Oma-Sora).
// - `looping`: continuous animation (used while downloading).
// - `playOnce()`: single eased animation cycle that settles smoothly to rest
//   (used in the popup header on open, like Elsewhen's globe).
// When neither is active, it stays static at zero CPU cost.
Item {
  id: root

  property bool looping: false
  property bool playingOnce: false
  property color ink: Commons.Color.foreground
  property color accent: Commons.Color.accent

  implicitWidth: Style.bar.iconCanvas
  implicitHeight: Style.bar.iconCanvas

  property real phase: 0.0
  readonly property bool animating: looping || playingOnce
  property real activeMix: animating ? 1.0 : 0.0

  Behavior on activeMix {
    NumberAnimation {
      duration: Style.duration(root.animating ? 200 : 320)
      easing.type: Easing.OutCubic
    }
  }

  function playOnce() {
    if (Style.duration(100) <= 0 || looping) return
    onceAnim.stop()
    playingOnce = true
    onceAnim.restart()
  }

  // Single smooth eased cycle on open (0 -> 2π) that comes gently to rest.
  NumberAnimation {
    id: onceAnim
    target: root
    property: "phase"
    from: 0
    to: Math.PI * 2
    duration: 1400
    easing.type: Easing.InOutCubic
    onStopped: {
      if (!root.looping) {
        root.playingOnce = false
        root.phase = 0
      }
    }
  }

  // Continuous smooth loop while downloading (`looping === true`).
  NumberAnimation on phase {
    from: 0
    to: Math.PI * 2
    duration: 1500
    loops: Animation.Infinite
    running: root.looping && Style.duration(100) > 0
  }

  onLoopingChanged: {
    if (looping) {
      onceAnim.stop()
      playingOnce = false
    } else if (!playingOnce) {
      phase = 0
    }
  }

  Component.onCompleted: canvas.requestPaint()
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
    renderStrategy: Canvas.Immediate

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
      ctx.clearRect(0, 0, width, height)
      const s = Math.min(width, height)
      const ox = (width - s) / 2
      const oy = (height - s) / 2
      const strokeW = Math.max(1.3, s * 0.088)
      const fw = s * 0.90
      const fh = s * 0.72
      const fx = ox + (s - fw) / 2
      const fy = oy + (s - fh) / 2
      const rad = s * 0.16

      const mix = root.activeMix
      const frameColor = mix > 0.3 ? root.accent : root.ink

      ctx.save()
      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.clip()

      if (mix > 0.02) {
        ctx.fillStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18 * mix)
        ctx.fillRect(fx, fy, fw, fh)
      }

      // Sun arcs smoothly across the sky and settles gently back at rest.
      const sunBaseX = fx + fw * 0.28
      const sunBaseY = fy + fh * 0.34
      const orbitX = fx + fw * (0.20 + 0.60 * (0.5 - 0.5 * Math.cos(root.phase)))
      const orbitY = fy + fh * (0.46 - 0.22 * Math.sin(root.phase))
      const sunX = sunBaseX + (orbitX - sunBaseX) * mix
      const sunY = sunBaseY + (orbitY - sunBaseY) * mix
      const sunR = Math.max(1.5, s * (0.105 + 0.02 * mix))
      ctx.beginPath()
      ctx.arc(sunX, sunY, sunR, 0, Math.PI * 2, false)
      ctx.fillStyle = mix > 0.2 ? root.accent : root.ink
      ctx.fill()

      // Back horizon wave.
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      for (let i = 0; i <= 16; i++) {
        const u = i / 16
        const x = fx + u * fw
        const y = fy + fh * (0.60 + 0.10 * Math.sin((u * Math.PI * 2) + root.phase))
        ctx.lineTo(x, y)
      }
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.34 + 0.14 * mix)
      ctx.fill()

      // Front horizon wave moving faster in opposite phase for parallax.
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      for (let i = 0; i <= 16; i++) {
        const u = i / 16
        const y = fy + fh * (0.74 + 0.12 * Math.sin((u * Math.PI * 2.5) - root.phase * 2.0))
        ctx.lineTo(fx + u * fw, y)
      }
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.78)
      ctx.fill()

      ctx.restore()

      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.strokeStyle = frameColor
      ctx.lineWidth = strokeW
      ctx.stroke()
    }
  }
}
