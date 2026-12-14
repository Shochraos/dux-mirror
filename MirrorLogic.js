// Mirror state engine: decides what to do from Hyprland monitor snapshots.
// The host performs all I/O (monitor queries, hyprctl commands, alerts).

var START_TIMEOUT = 10000;
var STOP_TIMEOUT = 5000;
var SAFE_NAME = /^[A-Za-z0-9_.-]+$/;

function internal(output) {
    return output.internal === true || /^(eDP|LVDS|DSI)$/i.test(output.connectorType || "") || /^(eDP|LVDS|DSI)(-|$)/i.test(output.name);
}

function isMirror(output) {
    return output.mirrorOf !== undefined && output.mirrorOf !== null && output.mirrorOf !== "none" && output.mirrorOf !== "";
}

function usable(output) {
    return typeof output.name === "string" && output.name.length > 0 && output.disabled !== true && output.dpmsStatus !== false && output.width > 0 && output.height > 0 && !isMirror(output);
}

// Returns the first native mirror as { source, target } output names, or null.
function observedMirror(outputs) {
    for (var i = 0; i < outputs.length; i++) {
        var target = outputs[i];
        if (!isMirror(target))
            continue;
        var source = outputs.find(function(o) { return String(o.id) === String(target.mirrorOf); });
        if (source)
            return { source: source.name, target: target.name };
    }
    return null;
}

// Names are checked against SAFE_NAME before they reach this Lua snippet.
function mirrorCommand(hyprctl, source, target) {
    return [hyprctl, "eval", 'hl.monitor({ output = "' + target + '", mirror = "' + source + '" })'];
}

// Default pair: an external display stays the desktop, an internal panel copies it.
function defaultPair(outputs) {
    var external = outputs.filter(function(o) { return !o.internal; });
    var source = (external[0] || outputs[0]).name;
    var others = outputs.filter(function(o) { return o.name !== source; });
    var panel = others.find(function(o) { return o.internal; });
    return { source: source, target: (panel || others[0]).name };
}

function create(host) {
    var state = { phase: "idle", message: "Off", outputs: [], source: "", target: "", active: false };
    var sequence = 0;
    var request = 0;
    var intent = "refresh";
    var command = 0;
    var commandKind = "";
    var reloadQueued = false;
    var deadline = 0;
    var failure = "";
    var mirrorStillSet = false;
    var disposed = false;

    function publish() { host.publish(Object.assign({}, state)); }
    function phase(value, message) {
        state.phase = value;
        state.message = message;
        state.active = value === "active";
        publish();
    }
    function settle(message, error) {
        state.source = "";
        state.target = "";
        phase(error ? "error" : "idle", message || "Off");
    }
    function query(action) {
        intent = action;
        request = ++sequence;
        host.query(request);
    }
    function run(kind, argv) {
        command = ++sequence;
        commandKind = kind;
        host.run(command, argv);
    }
    // Reloading restores the configured monitor rules, which drops the runtime mirror rule.
    function stop(message) {
        failure = message || "";
        mirrorStillSet = false;
        deadline = host.now() + STOP_TIMEOUT;
        request = 0;
        phase("stopping", "Stopping…");
        if (command)
            reloadQueued = true;
        else
            run("reload", [host.hyprctl, "reload"]);
    }
    function launch() {
        var names = state.outputs.map(function(o) { return o.name; });
        if (state.source === state.target || names.indexOf(state.source) < 0 || names.indexOf(state.target) < 0) {
            settle("A selected display is unavailable. Wake or enable it, then try again.", true);
            return;
        }
        if (!SAFE_NAME.test(state.source) || !SAFE_NAME.test(state.target)) {
            settle("Display names contain unsupported characters.", true);
            return;
        }
        deadline = host.now() + START_TIMEOUT;
        phase("starting", "Starting…");
        run("start", mirrorCommand(host.hyprctl, state.source, state.target));
    }
    function adopt(mirror) {
        state.source = mirror.source;
        state.target = mirror.target;
        phase("active", mirror.source + " → " + mirror.target);
    }
    function chooseFromClick() {
        if (state.outputs.length < 2) {
            settle("Two awake, enabled displays are needed.");
            host.inform(state.message);
            return;
        }
        var panels = state.outputs.filter(function(o) { return o.internal; });
        var pair = defaultPair(state.outputs);
        state.source = pair.source;
        state.target = pair.target;
        if (panels.length === 1 && state.outputs.length === 2)
            launch();
        else
            phase("choosing", "Choose source and destination");
    }
    // A mirror vanished without Stop. If one of its displays left, the runtime rule
    // would re-mirror on replug, so reload; otherwise something else already reset it.
    function ended(outputs) {
        var gone = [state.source, state.target].some(function(name) {
            var output = outputs.find(function(o) { return o.name === name; });
            return !output || output.disabled === true;
        });
        if (gone)
            stop("");
        else
            settle();
    }
    function snapshot(ticket, outputs, error) {
        if (disposed || !request || ticket !== request)
            return;
        request = 0;
        var action = intent;
        intent = "refresh";
        if (error) {
            if (state.phase === "checking")
                settle(error, true);
            return;
        }
        state.outputs = outputs.filter(usable).map(function(o) { return Object.assign({}, o, { internal: internal(o) }); });
        var mirror = observedMirror(outputs);
        if (state.phase === "stopping") {
            if (!command && mirror)
                mirrorStillSet = true;
            if (!command && !mirror)
                settle(failure, !!failure);
            else
                publish();
        } else if (state.phase === "starting") {
            var started = !command && mirror && mirror.source === state.source && mirror.target === state.target;
            if (started)
                adopt(mirror);
            else
                publish();
        } else if (state.phase === "active") {
            if (mirror)
                adopt(mirror);
            else
                ended(outputs);
        } else if (action === "toggle") {
            if (mirror) {
                adopt(mirror);
                stop("");
            } else
                chooseFromClick();
        } else if (action === "launch")
            launch();
        else if (mirror)
            adopt(mirror);
        else if (state.phase === "choosing" && state.outputs.length < 2) {
            settle("Two awake, enabled displays are needed.");
            host.inform(state.message);
        } else
            publish();
    }
    function completed(token, code, stdout) {
        if (disposed || token !== command)
            return;
        var kind = commandKind;
        var reply = String(stdout || "").trim();
        command = 0;
        commandKind = "";
        if (reloadQueued) {
            reloadQueued = false;
            deadline = host.now() + STOP_TIMEOUT;
            run("reload", [host.hyprctl, "reload"]);
            return;
        }
        if (code !== 0 || reply !== "ok") {
            var detail = reply || "hyprctl exited with " + code + ".";
            settle((kind === "start" ? "Could not start the mirror: " : "Could not reload Hyprland: ") + detail, true);
            return;
        }
        query("refresh");
    }
    function toggle() {
        if (disposed || state.phase === "stopping")
            return;
        if (state.phase === "active" || state.phase === "starting") {
            stop("");
            return;
        }
        if (state.phase === "choosing" || state.phase === "checking") {
            request = 0;
            settle();
            return;
        }
        phase("checking", "Checking displays…");
        query("toggle");
    }
    function select(source, target) {
        if (disposed || state.phase !== "choosing")
            return;
        state.source = source;
        state.target = target;
        if (!source || !target || source === target) {
            state.message = "Choose two different displays.";
            publish();
            return;
        }
        phase("checking", "Checking selection…");
        query("launch");
    }
    function refresh() {
        if (!disposed && !request && !command && state.phase !== "checking")
            query("refresh");
    }
    function tick() {
        if (disposed || (state.phase !== "starting" && state.phase !== "stopping"))
            return;
        if (host.now() < deadline)
            refresh();
        else if (state.phase === "starting")
            stop("The mirror did not start within 10 seconds.");
        else if (command || request)
            return;
        else if (mirrorStillSet)
            settle("The mirror is still set in your display configuration. Change it in display settings.", true);
        else
            settle("The mirror did not stop within 5 seconds.", true);
    }
    function cancel() {
        if (state.phase === "choosing") {
            request = 0;
            settle();
        }
    }
    function dispose() {
        disposed = true;
        request = 0;
    }
    publish();
    return { toggle: toggle, select: select, refresh: refresh, snapshot: snapshot, completed: completed, tick: tick, cancel: cancel, dispose: dispose };
}
