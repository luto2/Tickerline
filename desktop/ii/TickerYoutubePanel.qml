// SPDX-License-Identifier: GPL-3.0-only (builds on end-4/dots-hyprland, see LICENSE)
// Tickerline YouTube panel: one block per channel. Used twice: on the wallpaper (behind every
// window) and in the popup of the bar button. Titles come from the web, so every Text is PlainText.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    readonly property string sans: Appearance.font.family.main
    readonly property string mono: Appearance.font.family.monospace
    readonly property string display: Appearance.font.family.expressive
    readonly property var stats: TickerYoutube.stats

    implicitWidth: 400
    implicitHeight: column.implicitHeight
    color: Qt.alpha("{{surface-overlay}}", 0.92)
    border { width: 1; color: "{{border}}" }

    component TickerText: Text {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font { family: root.sans; pointSize: 10 }
        color: "{{text}}"
    }
    component TickerFigure: ColumnLayout {
        property string label
        property string value
        property color tone: "{{text}}"
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 2
        TickerText { Layout.fillWidth: true; text: parent.label; font { family: root.mono; pointSize: 8 } color: "{{text-faint}}" }
        TickerText { Layout.fillWidth: true; text: parent.value; font { family: root.mono; pointSize: 11; weight: Font.DemiBold } color: parent.tone }
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 8
            Layout.leftMargin: 16
            spacing: 8
            TickerText {
                text: "YOUTUBE"
                font { family: root.display; pointSize: 9; weight: Font.DemiBold; letterSpacing: 1 }
                color: "{{text-faint}}"
            }
            TickerText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: root.stats.error !== "" ? root.stats.error
                    : root.stats.updated ? Qt.formatTime(new Date(root.stats.updated * 1000), "HH:mm") : ""
                font { family: root.stats.error !== "" ? root.sans : root.mono; pointSize: 9 }
                color: root.stats.error !== "" ? "{{warning}}" : "{{text-faint}}"
            }
            MouseArea {
                id: refreshButton
                implicitWidth: 32
                implicitHeight: 32
                hoverEnabled: true
                onClicked: TickerYoutube.refresh(true)
                Rectangle {
                    anchors.fill: parent
                    color: refreshButton.pressed ? "{{surface-pressed}}" : refreshButton.containsMouse ? "{{surface-hover}}" : "transparent"
                    border { width: 1; color: "{{border}}" }
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: TickerYoutube.loading ? "hourglass_empty" : "refresh"
                    iconSize: 18
                    fill: 1
                    color: "{{text-muted}}"
                }
            }
        }

        Repeater {
            model: root.stats.channels
            MouseArea {
                id: channel
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: block.implicitHeight + 32
                hoverEnabled: true
                onClicked: Qt.openUrlExternally("https://www.youtube.com/channel/" + modelData.id)

                Rectangle {
                    anchors { fill: parent; leftMargin: 1; rightMargin: 1; bottomMargin: 1 }
                    color: channel.containsMouse ? "{{surface-hover}}" : "transparent"
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    color: "{{border}}"
                }

                ColumnLayout {
                    id: block
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        Rectangle { // logo in a square, like every app icon here; the first letter without one
                            implicitWidth: 32
                            implicitHeight: 32
                            color: "{{surface-highest}}"
                            TickerText {
                                anchors.centerIn: parent
                                visible: logo.status !== Image.Ready
                                text: channel.modelData.title.charAt(0)
                                font { family: root.mono; pointSize: 11; weight: Font.DemiBold }
                                color: "{{text-muted}}"
                            }
                            Image {
                                id: logo
                                anchors.fill: parent
                                source: channel.modelData.avatar ? "file://" + channel.modelData.avatar : ""
                                sourceSize { width: 64; height: 64 }
                            }
                        }
                        TickerText {
                            Layout.fillWidth: true
                            text: channel.modelData.title
                            font.weight: Font.DemiBold
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        TickerFigure { label: "SUBS"; value: TickerYoutube.num(channel.modelData.subscribers) }
                        TickerFigure { label: "VIEWS"; value: TickerYoutube.num(channel.modelData.views) }
                        TickerFigure { label: TickerYoutube.gainLabel(channel.modelData); value: TickerYoutube.gain(channel.modelData) }
                    }

                    MouseArea {
                        id: newest
                        readonly property var video: channel.modelData.newest
                        visible: !!video
                        Layout.fillWidth: true
                        implicitHeight: newestRow.implicitHeight
                        hoverEnabled: true
                        onClicked: Qt.openUrlExternally("https://youtu.be/" + video.id)
                        RowLayout {
                            id: newestRow
                            anchors { left: parent.left; right: parent.right }
                            spacing: 8
                            TickerText {
                                Layout.fillWidth: true
                                text: newest.video?.title ?? ""
                                font { pointSize: 9; underline: newest.containsMouse }
                                color: "{{text-muted}}"
                            }
                            MaterialSymbol { text: "visibility"; iconSize: 14; fill: 1; color: "{{text-faint}}" }
                            TickerText { text: TickerYoutube.num(newest.video?.views); font { family: root.mono; pointSize: 9 } }
                            MaterialSymbol { text: "thumb_up"; iconSize: 14; fill: 1; color: "{{text-faint}}" }
                            TickerText { text: TickerYoutube.num(newest.video?.likes); font { family: root.mono; pointSize: 9 } }
                        }
                    }
                }
            }
        }
    }
}
