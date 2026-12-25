pragma Singleton

// SPDX-License-Identifier: GPL-3.0-only (builds on end-4/dots-hyprland, see LICENSE)
// Tickerline: YouTube numbers for the bar button and the desktop panel. youtube_stats.py does the
// requests and keeps the API key; this only runs it, on a timer and on refresh().
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var stats: ({ configured: false, error: "", updated: 0, channels: [] })
    readonly property bool configured: stats.configured
    readonly property bool loading: fetcher.running
    property string openScreen: "" // name of the screen whose popup is open, "" = closed

    property bool again: false // a reload that came in while the script was running

    // force: skip the 15 minute cache. The script still waits 30 seconds between requests
    function refresh(force) {
        if (fetcher.running)
            return;
        again = false;
        fetcher.command = ["python3", "@@SCRIPT@@", "fetch", "--max-age", force ? "30" : "840"];
        fetcher.running = true;
    }
    function toggle(screenName) {
        openScreen = openScreen === screenName ? "" : screenName;
        if (openScreen !== "")
            refresh(true);
    }

    function num(n) {
        return n === null || n === undefined ? "–" : Number(n).toLocaleString(Qt.locale("en_US"), "f", 0);
    }
    function gain(c) {
        return c.gained === null || c.gained === undefined ? "–" : (c.gained >= 0 ? "+" : "−") + num(Math.abs(c.gained));
    }
    // Under 24 hours of history the label says how much there really is
    function gainLabel(c) {
        return !c.gained_hours ? "24 H" : c.gained_hours < 1 ? "<1 H" : `${Math.floor(c.gained_hours)} H`;
    }

    Component.onCompleted: refresh(false)

    IpcHandler {
        target: "tickerYoutube"
        // The settings window calls this after every change
        function reload(): void {
            if (fetcher.running)
                root.again = true;
            else
                root.refresh(false);
        }
    }
    Process {
        id: fetcher
        onExited: if (root.again) Qt.callLater(root.refresh, false)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.stats = JSON.parse(text);
                } catch (e) {
                    console.warn("[TickerYoutube] no usable output from youtube_stats.py");
                }
            }
        }
    }
    Timer {
        interval: 5 * 60 * 1000 // looks at the cache; the script asks YouTube every 15 minutes
        running: root.configured // off = nothing runs
        repeat: true
        onTriggered: root.refresh(false)
    }
}
