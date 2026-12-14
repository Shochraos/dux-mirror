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
            hyprctl: Runtime.hyprctlExecutable,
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
            run: function (token, argv) {
                commandComponent.createObject(root, {
                    token: token
                }).start(argv);
            }
        });
        // Pick up a mirror that outlived an earlier shell or plugin instance.
        if (CompositorService.isHyprland)
            engine.refresh();
    }

    Component.onDestruction: engine?.dispose()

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
            if (/^(monitor|configreloaded)/.test(event.name))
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
            if (CompositorService.isHyprland)
                root.engine?.refresh();
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: root.mirrorState.phase === "starting" || root.mirrorState.phase === "stopping"
        onTriggered: root.engine?.tick()
    }

    // One hyprctl command (eval or reload); reports its reply text to the engine once.
    Component {
        id: commandComponent
        Item {
            id: commandJob
            property int token: 0
            property bool done: false

            function start(argv) {
                process.command = argv;
                process.running = true;
                deadline.start();
            }
            function finish(code, text) {
                if (done)
                    return;
                done = true;
                deadline.stop();
                root.engine?.completed(token, code, text);
                destroy();
            }
            Process {
                id: process
                stdout: StdioCollector {
                    id: reply
                }
                onExited: (exitCode, exitStatus) => commandJob.finish(exitCode, reply.text)
            }
            Timer {
                id: deadline
                interval: 3000
                onTriggered: commandJob.finish(-1, "hyprctl did not answer within 3 seconds.")
            }
        }
    }

    // One read-only `hyprctl monitors all -j` query.
    Component {
        id: snapshotComponent
        Item {
            id: snapshotJob
            property int ticket: 0
            property bool done: false

            function start() {
                monitors.running = true;
                queryDeadline.start();
            }
            function deliver(outputs, error) {
                if (done)
                    return;
                done = true;
                queryDeadline.stop();
                root.engine?.snapshot(ticket, outputs, error);
                if (root.queryJob === snapshotJob)
                    root.queryJob = null;
                destroy();
            }
            function parse(code) {
                if (code !== 0) {
                    deliver([], "Could not read Hyprland displays.");
                    return;
                }
                try {
                    const outputs = JSON.parse(monitorText.text);
                    if (!Array.isArray(outputs))
                        throw new Error("Unexpected response");
                    deliver(outputs, "");
                } catch (error) {
                    deliver([], "Invalid Hyprland display response.");
                }
            }
            Process {
                id: monitors
                command: [Runtime.hyprctlExecutable, "monitors", "all", "-j"]
                stdout: StdioCollector {
                    id: monitorText
                }
                onExited: (exitCode, exitStatus) => snapshotJob.parse(exitCode)
            }
            Timer {
                id: queryDeadline
                interval: 3000
                onTriggered: snapshotJob.deliver([], "Hyprland query timed out. Check hyprctl and the session environment.")
            }
        }
    }
}
