pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Quickshell.Hyprland
import qs.Modules.Plugins
import qs.Services
import "MirrorLogic.js" as Logic
import "Runtime.js" as Runtime

PluginComponent {
    id: root

    property var mirrorState: ({
            phase: "idle",
            message: "Off",
            outputs: [],
            active: false
        })
    property var engine: null
    property var child: null
    property var queryJob: null

    function toggle() {
        if (!CompositorService.isHyprland) {
            ToastService.showError("Mirroring requires Hyprland.");
            return;
        }
        engine?.toggle();
    }

    Component.onCompleted: {
        engine = Logic.create({
            executable: Runtime.mirrorExecutable,
            now: function () {
                return Date.now();
            },
            publish: function (value) {
                if (value.phase === "error" && (root.mirrorState.phase !== "error" || root.mirrorState.message !== value.message))
                    ToastService.showError(value.message);
                root.mirrorState = value;
            },
            inform: function (message) {
                ToastService.showError(message);
            },
            query: function (ticket) {
                if (root.queryJob)
                    root.queryJob.destroy();
                root.queryJob = snapshotComponent.createObject(root, {
                    ticket: ticket
                });
                root.queryJob.start();
            },
            launch: function (token, argv) {
                root.child = mirrorComponent.createObject(root, {
                    token: token,
                    command: argv
                });
                root.child.running = true;
            },
            terminate: function (token) {
                if (root.child && root.child.token === token) {
                    root.child.running = false;
                    killDeadline.restart();
                }
            }
        });
    }

    Component.onDestruction: {
        engine?.dispose();
        if (child && child.processId > 0)
            child.signal(9);
    }

    onMirrorStateChanged: {
        if (mirrorState.phase === "choosing" && !picker.shouldBeVisible)
            picker.open();
        else if (mirrorState.phase !== "choosing" && picker.shouldBeVisible)
            picker.close();
    }

    MirrorPicker {
        id: picker
        controller: root
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitorremoved")
                root.engine?.outputLost(event.data);
            if (/^(monitor|configreloaded|openwindow|closewindow|movewindow|fullscreen|workspace|dpms)/.test(event.name))
                refreshDebounce.restart();
        }
    }

    Connections {
        target: Hyprland.monitors
        function onValuesChanged() {
            refreshDebounce.restart();
        }
    }

    Timer {
        id: refreshDebounce
        interval: 100
        onTriggered: {
            if (root.mirrorState.phase !== "idle" && root.mirrorState.phase !== "error")
                root.engine?.refresh();
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: root.mirrorState.phase === "starting"
        onTriggered: root.engine?.tick()
    }

    Timer {
        interval: 5000
        repeat: true
        running: root.mirrorState.phase === "active" || root.mirrorState.phase === "choosing"
        onTriggered: root.engine?.refresh()
    }

    Timer {
        id: killDeadline
        interval: 1500
        onTriggered: {
            if (root.child && root.mirrorState.phase === "stopping" && root.child.processId > 0)
                root.child.signal(9);
        }
    }

    Component {
        id: mirrorComponent
        Process {
            id: mirror
            property int token: 0
            property bool finished: false
            property string stderrTail: ""
            stderr: SplitParser {
                splitMarker: ""
                onRead: data => mirror.stderrTail = (mirror.stderrTail + data.slice(-600)).slice(-600)
            }
            onStarted: root.engine?.started(token, Number(processId))
            onExited: (exitCode, exitStatus) => {
                finished = true;
                if (root.child === mirror)
                    root.child = null;
                root.engine?.exited(token, exitCode, stderrTail.trim());
                destroy();
            }
            onRunningChanged: {
                if (!running && !finished)
                    Qt.callLater(function () {
                        if (mirror.finished || mirror.running)
                            return;
                        mirror.finished = true;
                        if (root.child === mirror)
                            root.child = null;
                        root.engine?.failed(mirror.token);
                        mirror.destroy();
                    });
            }
        }
    }

    Component {
        id: snapshotComponent
        Item {
            id: job
            property int ticket: 0
            property int completed: 0
            property bool failed: false

            function start() {
                monitors.running = true;
                clients.running = true;
                queryDeadline.start();
            }
            function finish(code) {
                if (failed)
                    return;
                if (code !== 0) {
                    fail("Could not read Hyprland displays and clients.");
                    return;
                }
                completed++;
                if (completed !== 2)
                    return;
                queryDeadline.stop();
                try {
                    const outputs = JSON.parse(monitorText.text);
                    const windows = JSON.parse(clientText.text);
                    if (!Array.isArray(outputs) || !Array.isArray(windows))
                        throw new Error("Unexpected response");
                    root.engine?.snapshot(ticket, outputs, windows, "");
                } catch (error) {
                    root.engine?.snapshot(ticket, [], [], "Invalid Hyprland display or client response.");
                }
                if (root.queryJob === job)
                    root.queryJob = null;
                destroy();
            }
            function fail(message) {
                if (failed)
                    return;
                failed = true;
                root.engine?.snapshot(ticket, [], [], message);
                if (root.queryJob === job)
                    root.queryJob = null;
                destroy();
            }
            Process {
                id: monitors
                command: [Runtime.hyprctlExecutable, "monitors", "all", "-j"]
                stdout: StdioCollector {
                    id: monitorText
                }
                onExited: (exitCode, exitStatus) => job.finish(exitCode)
            }
            Process {
                id: clients
                command: [Runtime.hyprctlExecutable, "clients", "-j"]
                stdout: StdioCollector {
                    id: clientText
                }
                onExited: (exitCode, exitStatus) => job.finish(exitCode)
            }
            Timer {
                id: queryDeadline
                interval: 3000
                onTriggered: job.fail("Hyprland query timed out. Check hyprctl and the session environment.")
            }
        }
    }
}
