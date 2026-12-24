import QtQuick
import QtQuick.Effects
import QtMultimedia
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "../plugins/io.github.sirjul1337.lock-explorer/designs"

DesignBase {
  id: lock
  // Keep any bottom-aligned media controls clear of the top-center clock.
  mediaStripAtBottom: true

  property bool promptOpen: false
  readonly property bool showPrompt: !lock.unlockPlayback && (promptOpen || lock.passwordText.length > 0 || lock.errorState || lock.authenticatingPassword)

  inputItem: showPrompt ? field.input : gate
  onShowPromptChanged: Qt.callLater(lock.forcePasswordFocus)

  readonly property string uiFont: "Adwaita Sans"
  readonly property int clockSize: Math.round(Style.font.baseSize * 10)
  readonly property int dateSize: Math.round(Style.font.baseSize * 1.65)

  readonly property bool hasVideoBg: lock.videoUrl.length > 0
  readonly property bool mapped: visible && Window.window !== null && Window.window.visible

  property bool videoFailed: false
  property int lastPosMs: 0
  property bool frameCapturedForSession: false
  readonly property string wallreelCli: Quickshell.env("HOME") + "/.config/omarchy/plugins/io.github.aniket1995.wallreel/bin/wallreel"

  function localVideoPath() {
    var u = String(lock.videoUrl || "")
    if (u.indexOf("file://") !== 0) return ""
    return decodeURIComponent(u.slice(7))
  }

  function captureUnlockFrame() {
    if (lock.snapshotMode || lock.frameCapturedForSession || lock.lastPosMs <= 0) return
    var p = lock.localVideoPath()
    if (!p) return
    lock.frameCapturedForSession = true
    Quickshell.execDetached([lock.wallreelCli, "capture-frame", p, String(lock.lastPosMs)])
  }

  onMappedChanged: {
    if (mapped) {
      frameCapturedForSession = false
    } else if (lastPosMs > 0) {
      captureUnlockFrame()
    }
  }
  Component.onDestruction: captureUnlockFrame()

  readonly property bool videoReady: playerLoader.item ? playerLoader.item.ready : false
  readonly property bool videoShowing: playerLoader.item ? playerLoader.item.showing : false
  property real scrimDim: lock.showPrompt ? 0.36 : 0.0

  // Lightweight unlock: let UnlockLayer dissolve straight onto the static
  // wallpaper without slowing playback or running ffmpeg on every unlock.
  handlesUnlock: false

  Behavior on scrimDim { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

  onVideoUrlChanged: videoFailed = false

  // Background source: static desktop wallpaper underneath with the looping
  // video fading in smoothly over it when the lock screen opens.
  Item {
    id: bgSource
    anchors.fill: parent

    Wallpaper {
      anchors.fill: parent
      lock: lock
      blur: 0.0
      dim: 0.0
      contrast: 0.0
      vignette: false
    }

    Loader {
      id: playerLoader
      anchors.fill: parent
      active: lock.mapped && lock.hasVideoBg && !lock.videoFailed
      sourceComponent: Item {
        readonly property bool ready: player.hasVideo && player.error === MediaPlayer.NoError
        readonly property bool showing: player.hasVideo && player.playbackState === MediaPlayer.PlayingState

        function sync() {
          if (lock.videoPlaying && lock.screenAwake) player.play()
          else player.pause()
        }

        MediaPlayer {
          id: player
          source: lock.videoUrl
          videoOutput: videoOut
          loops: MediaPlayer.Infinite
          audioOutput: AudioOutput { muted: true }
          onPositionChanged: {
            if (lock.mapped && !lock.snapshotMode && position > 0) lock.lastPosMs = Math.floor(position)
          }
          onErrorOccurred: function(error, errorString) {
            lock.videoFailed = true
            console.warn("Oma-Sora lock: cannot play", lock.videoUrl, errorString)
          }
        }

        VideoOutput {
          id: videoOut
          anchors.fill: parent
          fillMode: VideoOutput.PreserveAspectCrop
          opacity: lock.videoShowing ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
        }

        Component.onCompleted: sync()
      }
    }
  }

  // Lightweight scrim while entering password (no live GPU blur shader pass)
  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, lock.scrimDim)
  }

  // Smooth edge vignette
  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.28) }
      GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.04) }
      GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
    }
  }

  onVideoPlayingChanged: if (playerLoader.item) playerLoader.item.sync()
  onScreenAwakeChanged: if (playerLoader.item) playerLoader.item.sync()

  // Holds keyboard focus before Space/click reveals the password field so the
  // Space key itself is not typed into the password.
  Item {
    id: gate
    width: 1
    height: 1
    focus: !lock.showPrompt
    Keys.onPressed: function(event) {
      if (!lock.inputEnabled) return
      lock.wakeRequested()
      if (lock.inputBlocked) {
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        lock.promptOpen = true
        event.accepted = true
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onClicked: {
      var wasBlocked = lock.inputBlocked
      lock.wakeRequested()
      if (!wasBlocked && !lock.showPrompt) lock.promptOpen = true
      lock.forcePasswordFocus()
    }
    onPositionChanged: lock.wakeRequested()
  }

  // Lock screen UI chrome
  Item {
    id: chrome
    anchors.fill: parent

    // Top-center date and big macOS-style 24h frosted-glass clock
    Item {
      id: clockWrap
      visible: !lock.hideTime
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: Math.round(lock.height * 0.065)
      width: clockContent.implicitWidth + 32
      height: clockContent.implicitHeight + 24

      // Small cropped background sample only behind the clock (lightweight GPU cost).
      ShaderEffectSource {
        id: clockBgSample
        anchors.fill: parent
        sourceItem: bgSource
        sourceRect: Qt.rect(clockWrap.x, clockWrap.y, clockWrap.width, clockWrap.height)
        live: true
        hideSource: false
        visible: false
      }

      // Offscreen solid mask of date + clock glyphs.
      Item {
        id: clockMask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        layer.smooth: true

        Column {
          anchors.centerIn: parent
          spacing: -Math.round(lock.clockSize * 0.06)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lock.date("ddd d MMM")
            color: "white"
            font.family: lock.uiFont
            font.pixelSize: lock.dateSize
            font.weight: Font.DemiBold
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lock.clock("HH:mm")
            color: "white"
            font.family: lock.uiFont
            font.pixelSize: lock.clockSize
            font.weight: Font.Bold
            font.letterSpacing: -3
            lineHeight: 0.92
          }
        }
      }

      // Blurred, brightened video frosted right inside the clock & date shapes.
      MultiEffect {
        anchors.fill: parent
        source: clockBgSample
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 0.65
        blurMax: 32
        brightness: 0.22
        saturation: 0.15
        maskEnabled: true
        maskSource: clockMask
        maskThresholdMin: 0.35
        maskSpreadAtMin: 0.08
      }

      // Subtle translucent glass tint + soft edge separation for readability on any frame.
      Column {
        id: clockContent
        anchors.centerIn: parent
        spacing: -Math.round(lock.clockSize * 0.06)
        layer.enabled: true
        layer.effect: MultiEffect {
          shadowEnabled: true
          shadowColor: Qt.rgba(0, 0, 0, 0.35)
          shadowBlur: 0.7
          shadowVerticalOffset: 2
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: lock.date("ddd d MMM")
          color: Qt.rgba(1, 1, 1, 0.56)
          font.family: lock.uiFont
          font.pixelSize: lock.dateSize
          font.weight: Font.DemiBold
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: lock.clock("HH:mm")
          color: Qt.rgba(1, 1, 1, 0.48)
          font.family: lock.uiFont
          font.pixelSize: lock.clockSize
          font.weight: Font.Bold
          font.letterSpacing: -3
          lineHeight: 0.92
        }
      }
    }

    // Bottom-center avatar, user name, and expandable pill password field
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Math.round(lock.height * 0.06)
      spacing: 10

      Avatar {
        anchors.horizontalCenter: parent.horizontalCenter
        lock: lock
        width: 58
        fontSize: Math.round(Style.font.baseSize * 2.1)
        borderWidth: 1
        borderColor: Qt.rgba(1, 1, 1, 0.35)
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: lock.displayName
        textFormat: Text.PlainText
        color: Qt.rgba(1, 1, 1, 0.95)
        font.family: lock.uiFont
        font.pixelSize: Style.font.heading
        font.weight: Font.DemiBold
        layer.enabled: true
        layer.effect: MultiEffect {
          shadowEnabled: true
          shadowColor: Qt.rgba(0, 0, 0, 0.55)
          shadowBlur: 0.7
          shadowVerticalOffset: 1
        }
      }

      Item {
        id: fieldWrap
        anchors.horizontalCenter: parent.horizontalCenter
        width: 280
        height: lock.showPrompt ? 44 : 0
        opacity: lock.showPrompt ? 1 : 0
        visible: lock.showPrompt || opacity > 0
        clip: true

        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        PasswordField {
          id: field
          lock: lock
          anchors.centerIn: parent
          width: 280
          height: 44
          radius: height / 2
          outlineThickness: 1
          fontScale: 0.92
          showLockGlyph: false
          placeholder: lock.tr("Enter Password")
          color: Qt.rgba(0, 0, 0, 0.34)
          textColor: Qt.rgba(1, 1, 1, 0.95)
          mutedColor: Qt.rgba(1, 1, 1, 0.65)
          outlineColor: Qt.rgba(1, 1, 1, 0.28)
        }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: lock.snapshotMode ? 0 : 1
        text: !lock.showPrompt
          ? (lock.fingerprintConfigured ? lock.fingerprintHint(lock.tr("Press Space or touch sensor")) : lock.tr("Press Space to unlock"))
          : (lock.failedAttempts > 0
            ? lock.tr(lock.failedAttempts === 1 ? "1 failed attempt" : "%1 failed attempts").arg(lock.failedAttempts)
            : (lock.fingerprintConfigured ? lock.fingerprintHint(lock.tr("Your password or fingerprint is required")) : lock.tr("Your password is required to unlock")))
        textFormat: Text.PlainText
        color: lock.failedAttempts > 0 ? Commons.Color.lock.textError : Qt.rgba(1, 1, 1, 0.78)
        font.family: lock.uiFont
        font.pixelSize: Style.font.bodySmall
        layer.enabled: true
        layer.effect: MultiEffect {
          shadowEnabled: true
          shadowColor: Qt.rgba(0, 0, 0, 0.55)
          shadowBlur: 0.6
          shadowVerticalOffset: 1
        }
      }
    }
  }
}
