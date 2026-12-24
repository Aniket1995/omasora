import QtQuick
import qs.Commons
import qs.Commons as Commons

// Signature minimal sky-frame icon for Wallreel (Oma-Sora).
// Every animated value (sun position, sun size, sky wash, accent color, and
// both horizon waves) is mathematically periodic on [0, 2π] and anchored at
// the exact resting icon geometry, so `playOnce()` lands pixel-for-pixel on
// the static icon with zero end-frame snap or jitter.
Item {
  id: root

  property bool looping: false
  property bool playingOnce: false
  property bool error: false
  property color ink: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color errorColor: Commons.Color.urgent

  implicitWidth: Style.bar.iconCanvas
  implicitHeight: Style.bar.iconCanvas

  // Normalized animation phase in [0, 2π]. Both 0 and 2π equal exact rest.
  property real phase: 0.0
  // Smooth color/glow intensity: bell curve (0 -> 1 -> 0) for `playOnce()`,
  // steady 1.0 while `looping` (downloading), 0.0 when idle.
  readonly property real loopMix: looping ? 1.0 : 0.0
  property real smoothedLoopMix: loopMix
  Behavior on smoothedLoopMix {
    NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic }
  }
  readonly property real onceMix: playingOnce ? Math.sin(Math.min(1.0, Math.max(0.0, phase / (Math.PI * 2))) * Math.PI) : 0.0
  readonly property real activeMix: Math.max(smoothedLoopMix, onceMix)

  function playOnce() {
    if (Style.duration(100) <= 0 || looping) return
    onceAnim.stop()
    phase = 0
    playingOnce = true
    onceAnim.restart()
  }

  // Single seamless cycle on open: accelerates gently, glides through the full
  // sky loop, and decelerates cleanly onto the exact resting icon frame.
  NumberAnimation {
    id: onceAnim
    target: root
    property: "phase"
    from: 0
    to: Math.PI * 2
    duration: 1800
    easing.type: Easing.InOutCubic
    onStopped: {
      if (!root.looping) {
        root.playingOnce = false
        root.phase = 0
      }
    }
  }

  // Continuous seamless loop while downloading (`looping === true`).
  NumberAnimation on phase {
    from: 0
    to: Math.PI * 2
    duration: 1600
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
  onErrorChanged: canvas.requestPaint()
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

    function lerpColor(a, b, t) {
      return Qt.rgba(
        a.r + (b.r - a.r) * t,
        a.g + (b.g - a.g) * t,
        a.b + (b.b - a.b) * t,
        a.a + (b.a - a.a) * t
      )
    }

    onPaint: {
      const ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      const s = Math.min(width, height)
      const ox = (width - s) / 2
      const oy = (height - s) / 2
      const strokeW = Math.max(1.3, s * 0.09)
      const fw = s * 0.90
      const fh = s * 0.72
      const fx = ox + (s - fw) / 2
      const fy = oy + (s - fh) / 2
      const rad = s * 0.16

      const mix = root.activeMix
      const frameColor = root.error && !root.looping
        ? root.errorColor
        : lerpColor(root.ink, root.accent, mix)

      ctx.save()
      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.clip()

      // Soft sky wash that smoothly breathes in and back out to 0.
      if (mix > 0.005) {
        ctx.fillStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.20 * mix)
        ctx.fillRect(fx, fy, fw, fh)
      }

      // Closed elliptical sky path anchored strictly at resting (0.28, 0.34).
      // Both phase = 0 and phase = 2π evaluate to the exact same pixel.
      const sweep = 0.5 - 0.5 * Math.cos(root.phase)   // 0 -> 1 -> 0
      const sunX = fx + fw * (0.28 + 0.44 * sweep)
      const sunY = fy + fh * (0.34 - 0.11 * Math.sin(root.phase))
      const sunR = Math.max(1.5, s * (0.105 + 0.02 * mix))
      ctx.beginPath()
      ctx.arc(sunX, sunY, sunR, 0, Math.PI * 2, false)
      ctx.fillStyle = frameColor
      ctx.fill()

      // Back horizon wave (1 full cycle over [0, 2π] -> exact resting match).
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      for (let i = 0; i <= 20; i++) {
        const u = i / 20
        const y = fy + fh * (0.60 + 0.10 * Math.sin(u * Math.PI * 2 + root.phase))
        ctx.lineTo(fx + u * fw, y)
      }
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.34 + 0.14 * mix)
      ctx.fill()

      // Front horizon wave (2 full cycles in reverse -> exact resting match).
      ctx.beginPath()
      ctx.moveTo(fx - 2, fy + fh + 2)
      for (let i = 0; i <= 20; i++) {
        const u = i / 20
        const y = fy + fh * (0.74 + 0.12 * Math.sin(u * Math.PI * 2.5 - root.phase * 2.0))
        ctx.lineTo(fx + u * fw, y)
      }
      ctx.lineTo(fx + fw + 2, fy + fh + 2)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(frameColor.r, frameColor.g, frameColor.b, 0.78)
      ctx.fill()

      ctx.restore()

      // Outer rounded sky-frame border.
      roundedRect(ctx, fx, fy, fw, fh, rad)
      ctx.strokeStyle = frameColor
      ctx.lineWidth = strokeW
      ctx.stroke()
    }
  }
}
