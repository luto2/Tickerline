// SPDX-License-Identifier: GPL-3.0-only (builds on end-4/dots-hyprland, see LICENSE)
// Tickerline: the YouTube page in ii's settings window. youtube_stats.py reads and writes the settings;
// changes go to it on stdin, so the API key never shows up in the process list, and it never sends the key back.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    property var settings: ({ enabled: false, has_key: false, api_url: "", default_api_url: "", channels: [], error: "" })
    readonly property bool busy: script.running
    property var pending: null // the change that is being saved, null while only reading

    function apply(change) {
        if (busy)
            return;
        pending = change;
        script.command = ["python3", "@@SCRIPT@@", "apply"];
        script.stdinEnabled = true;
        script.running = true;
    }

    Process {
        id: script
        running: true
        command: ["python3", "@@SCRIPT@@", "settings"]
        onStarted: {
            if (page.pending === null)
                return;
            write(JSON.stringify(page.pending));
            stdinEnabled = false; // closes stdin, the script starts working
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    page.settings = JSON.parse(text);
                } catch (e) {
                    return;
                }
                enableSwitch.checked = page.settings.enabled;
                if (page.pending === null || page.settings.error === "") {
                    keyField.text = "";
                    channelField.text = "";
                    addressField.text = page.settings.api_url;
                }
                if (page.pending !== null) // tell the running shell
                    Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "tickerYoutube", "reload"]);
                page.pending = null;
            }
        }
    }

    component TickerField: MaterialTextField {
        Layout.fillWidth: true
        enabled: !page.busy
    }
    component TickerAction: RippleButtonWithIcon {
        implicitHeight: 48
        enabled: !page.busy
    }
    component TickerHint: StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }

    ContentSection {
        icon: "smart_display"
        title: "YouTube panel"

        ConfigSwitch {
            id: enableSwitch
            buttonIcon: "check"
            text: "Show channel stats on the desktop and in the bar"
            enabled: !page.busy
            onCheckedChanged: {
                if (checked !== page.settings.enabled)
                    page.apply({ enabled: checked });
            }
        }
        NoticeBox {
            Layout.fillWidth: true
            visible: page.settings.error !== ""
            materialIcon: "warning"
            text: page.settings.error
        }
    }

    ContentSection {
        icon: "subscriptions"
        title: "Channels"

        TickerHint { text: page.settings.channels.length ? "The panel shows the channels that are switched on." : "No channels yet." }
        Repeater {
            model: page.settings.channels
            RowLayout {
                id: channel
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: 8
                spacing: 10
                StyledSwitch {
                    enabled: !page.busy
                    checked: channel.modelData.enabled
                    onClicked: page.apply({ check: { id: channel.modelData.id, enabled: checked } })
                }
                StyledText {
                    Layout.fillWidth: true
                    text: channel.modelData.title
                    textFormat: Text.PlainText // from the web
                    elide: Text.ElideRight
                }
                RippleButton {
                    implicitWidth: 35
                    implicitHeight: 35
                    enabled: !page.busy
                    onClicked: page.apply({ remove: channel.modelData.id })
                    contentItem: MaterialSymbol {
                        text: "close"
                        horizontalAlignment: Text.AlignHCenter
                        iconSize: 20
                        color: Appearance.colors.colSubtext
                    }
                    StyledToolTip { text: "Remove" }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            TickerField {
                id: channelField
                placeholderText: "Add a channel: @handle, channel ID or link"
                onAccepted: if (text.trim() !== "") page.apply({ add: text })
            }
            TickerAction {
                materialIcon: "add"
                mainText: "Add"
                onClicked: channelField.accepted()
            }
        }
    }

    ContentSection {
        icon: "key"
        title: "API"

        RowLayout {
            Layout.fillWidth: true
            TickerField {
                id: keyField
                placeholderText: page.settings.has_key ? "API key saved. Enter a new one to replace it" : "API key"
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: if (text.trim() !== "") page.apply({ api_key: text })
            }
            TickerAction {
                materialIcon: "save"
                mainText: "Save"
                onClicked: keyField.accepted()
            }
            TickerAction {
                visible: page.settings.has_key
                materialIcon: "delete"
                mainText: "Remove"
                onClicked: page.apply({ api_key: "" })
            }
        }
        TickerHint {
            text: "Make one in Google Cloud: enable YouTube Data API v3, then Credentials > Create credentials > API key, restricted to that API. It is stored in ~/.config/youtube-stats/config.json, readable only by you."
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            TickerField {
                id: addressField
                placeholderText: "API address, empty = " + page.settings.default_api_url
                inputMethodHints: Qt.ImhUrlCharactersOnly
                onAccepted: page.apply({ api_url: text })
            }
            TickerAction {
                materialIcon: "save"
                mainText: "Save"
                onClicked: addressField.accepted()
            }
        }
        TickerHint {
            text: "Only for your own server that answers like the YouTube Data API v3. It has to use https, and your API key is sent to it."
        }
    }
}
