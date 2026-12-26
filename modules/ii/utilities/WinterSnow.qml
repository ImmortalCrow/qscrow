pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Particles
import Quickshell
import Quickshell.Wayland
import qs.modules.common

/** Falling snow over every monitor while winter mode is on. */
Scope {
    id: root

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: snowLoader
            required property var modelData
            active: Persistent.states.winter.enable

            sourceComponent: PanelWindow {
                id: window

                screen: snowLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:winterSnow"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                mask: Region { item: null }

                ParticleSystem {
                    id: snow
                    anchors.fill: parent
                    running: Persistent.states.winter.enable
                }

                Emitter {
                    system: snow
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                    }
                    height: 1
                    emitRate: 12
                    lifeSpan: 12000
                    lifeSpanVariation: 4000
                    size: 10
                    sizeVariation: 8
                    velocity: AngleDirection {
                        angle: 90
                        angleVariation: 10
                        magnitude: 70
                        magnitudeVariation: 30
                    }
                    acceleration: PointDirection {
                        y: 6
                        yVariation: 6
                    }
                }

                // Slow sideways drift, so flakes sway instead of falling straight.
                Wander {
                    system: snow
                    xVariance: 60
                    pace: 700
                }

                ImageParticle {
                    system: snow
                    source: Quickshell.shellPath("assets/icons/snowflake-symbolic.svg")
                    // Snow stays white in both light and dark mode.
                    color: "#ffffff"
                    alpha: 0.85
                    alphaVariation: 0.35
                    autoRotation: true
                    rotationVariation: 180
                    rotationVelocityVariation: 20
                    // Built-in fade in/out over the particle's life. A custom
                    // affector used to do this, but it computed progress from
                    // the particle's birth time and emptied the screen after
                    // one lifespan.
                    entryEffect: ImageParticle.Fade
                }
            }
        }
    }
}
