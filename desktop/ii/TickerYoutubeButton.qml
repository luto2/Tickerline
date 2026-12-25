// SPDX-License-Identifier: GPL-3.0-only (builds on end-4/dots-hyprland, see LICENSE)
// Tickerline: YouTube icon in the bar. Click shows the panel above all windows; a click outside,
// Escape or a second click puts it away. Opening it also refreshes the numbers.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets

MouseArea {
    id: root
    readonly property string screenName: root.QsWindow.window?.screen?.name ?? ""
    readonly property bool popupOpen: screenName !== "" && TickerYoutube.openScreen === screenName

    visible: TickerYoutube.configured
    implicitWidth: 20
    implicitHeight: 40
    hoverEnabled: true
    onPressed: TickerYoutube.toggle(screenName)

    MaterialSymbol {
        anchors.centerIn: parent
        text: "smart_display"
        iconSize: 18
        fill: 1
        color: root.popupOpen ? "{{accent}}" : root.containsMouse ? "{{text}}" : "{{text-muted}}"
    }

    LazyLoader {
        active: root.popupOpen && TickerYoutube.configured
        component: PanelWindow {
            id: popup
            screen: root.QsWindow.window?.screen ?? null
            exclusiveZone: 0
            anchors { top: true; right: true }
            margins { top: 16; right: 16 }
            implicitWidth: panel.implicitWidth
            implicitHeight: panel.implicitHeight
            color: "transparent"
            WlrLayershell.namespace: "quickshell:tickerYoutube"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            Component.onCompleted: GlobalFocusGrab.addDismissable(popup)
            Component.onDestruction: GlobalFocusGrab.removeDismissable(popup)
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    TickerYoutube.openScreen = "";
                }
            }

            TickerYoutubePanel {
                id: panel
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: TickerYoutube.openScreen = ""
            }
        }
    }
}
