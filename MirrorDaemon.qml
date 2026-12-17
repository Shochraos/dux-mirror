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
                    root.queryJob.cancel();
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

    // One hyprctl command (eval or reload). Reports exit code and reply text once,
    // after the process exited and both output streams are complete.
    Component {
        id: commandComponent
        Item {
            id: commandJob
            property int token: 0
            property bool done: false
            property bool exited: false
            property int exitCode: -1
            property int streamsOpen: 2

            function start(argv) {
                process.command = argv;
                process.running = true;
                deadline.start();
            }
            function finishIfComplete() {
                if (!done && exited && streamsOpen === 0)
                    finish(exitCode, replyText.text.trim() || errorText.text.trim());
            }
            function finish(code, text) {
                if (done)
                    return;
                done = true;
                deadline.stop();
                process.running = false;
                root.engine?.completed(token, code, text);
                destroy();
            }
            Process {
                id: process
                stdout: StdioCollector {
                    id: replyText
                    onStreamFinished: {
                        commandJob.streamsOpen--;
                        commandJob.finishIfComplete();
                    }
                }
                stderr: StdioCollector {
                    id: errorText
                    onStreamFinished: {
                        commandJob.streamsOpen--;
                        commandJob.finishIfComplete();
                    }
                }
                onExited: (exitCode, exitStatus) => {
                    commandJob.exitCode = exitCode;
                    commandJob.exited = true;
                    commandJob.finishIfComplete();
                }
            }
            Timer {
                id: deadline
                interval: 3000
                onTriggered: commandJob.finish(-1, "hyprctl did not answer within 3 seconds.")
            }
        }
    }

    // One read-only `hyprctl monitors all -j` query. Delivers once, after the
    // process exited and its output is complete.
    Component {
        id: snapshotComponent
        Item {
            id: snapshotJob
            property int ticket: 0
            property bool done: false
            property bool exited: false
            property bool streamDone: false
            property int exitCode: -1

            function start() {
                monitors.running = true;
                queryDeadline.start();
            }
            function cancel() {
                if (done)
                    return;
                done = true;
                if (root.queryJob === snapshotJob)
                    root.queryJob = null;
                queryDeadline.stop();
                monitors.running = false;
                destroy();
            }
            function deliver(outputs, error) {
                if (done)
                    return;
                done = true;
                queryDeadline.stop();
                monitors.running = false;
                if (root.queryJob === snapshotJob)
                    root.queryJob = null;
                root.engine?.snapshot(ticket, outputs, error);
                destroy();
            }
            function parseIfComplete() {
                if (done || !exited || !streamDone)
                    return;
                if (exitCode !== 0) {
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
                    onStreamFinished: {
                        snapshotJob.streamDone = true;
                        snapshotJob.parseIfComplete();
                    }
                }
                onExited: (exitCode, exitStatus) => {
                    snapshotJob.exitCode = exitCode;
                    snapshotJob.exited = true;
                    snapshotJob.parseIfComplete();
                }
            }
            Timer {
                id: queryDeadline
                interval: 3000
                onTriggered: snapshotJob.deliver([], "Hyprland query timed out. Check hyprctl and the session environment.")
            }
        }
    }
}
