import qs.services
import QtQuick
import qs.modules.ii.onScreenDisplay

OsdValueIndicator {
    id: osdValues
    value: Audio.value
    to: Audio.value > 1.0 ? Audio.maxVolume : 1.0
    icon: Audio.outputMuted ? "volume_off" : "volume_up"
    name: Translation.tr("Volume")
    onUserMoved: newValue => Audio.setOutputVolume(newValue)
}
