import QtQuick
import QtMultimedia

Item {
    anchors.fill: parent

    MediaPlayer {
        id: player
        source: backend.previewVideoUrl
        videoOutput: output
        loops: MediaPlayer.Infinite
        audioOutput: AudioOutput { muted: true }
        Component.onCompleted: if (backend.previewVideoUrl !== "") play()
    }

    Connections {
        target: backend
        function onPreviewVideoUrlChanged() {
            if (backend.previewVideoUrl !== "")
                player.play()
            else
                player.stop()
        }
    }

    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
    }
}
