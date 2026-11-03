function internal(output) {
    return output.internal === true || /^(eDP|LVDS|DSI)$/i.test(output.connectorType || "") || /^(eDP|LVDS|DSI)(-|$)/i.test(output.name);
}

function usable(output) {
    return typeof output.name === "string" && output.name.length > 0 && output.disabled !== true && output.dpmsStatus !== false && output.width > 0 && output.height > 0 && (output.mirrorOf === undefined || output.mirrorOf === "none" || output.mirrorOf === "");
}

function create(host) {
    var state = { phase: "idle", message: "Off", outputs: [], source: "", target: "", active: false };
    var sequence = 0;
    var request = 0;
    var intent = "refresh";
    var child = 0;
    var pid = 0;
    var deadline = 0;
    var failure = "";
    var disposed = false;
    var clients = [];

    function publish() { host.publish(Object.assign({}, state)); }
    function phase(value, message) {
        state.phase = value;
        state.message = message;
        state.active = value === "active";
        publish();
    }
    function clear(message, error) {
        state.source = "";
        state.target = "";
        phase(error ? "error" : "idle", message || "Off");
    }
    function query(action) {
        intent = action;
        request = ++sequence;
        host.query(request);
    }
    function stop(message) {
        request = ++sequence;
        failure = message || "";
        if (!child) { clear(message, !!message); return; }
        phase("stopping", message ? "Stopping: " + message : "Stopping…");
        host.terminate(child);
    }
    function pairError() {
        var source = state.outputs.find(function(o) { return o.name === state.source; });
        var target = state.outputs.find(function(o) { return o.name === state.target; });
        if (!source || !target) return "A selected display is unavailable. Wake or enable it, then try again.";
        if (source.name === target.name) return "Choose two different displays.";
        if (clients.some(function(c) { return c.mapped && c.monitor === source.id && (c.pid === pid && pid > 0 || /wl[-_]mirror/i.test(c.class || "")); }))
            return "A mirror window is on the source display. Close or move it before starting.";
        return "";
    }
    function launch() {
        var error = pairError();
        if (error) { clear(error, true); return; }
        child = ++sequence;
        pid = 0;
        failure = "";
        deadline = host.now() + 10000;
        phase("starting", "Starting… Click to stop");
        host.launch(child, [host.executable, "--fullscreen-output", state.target, "--", state.source]);
    }
    function snapshot(ticket, outputs, windows, error) {
        if (disposed || ticket !== request) return;
        request = 0;
        if (error) {
            if (child) stop(error);
            else clear(error, true);
            return;
        }
        state.outputs = outputs.filter(usable).map(function(o) { return Object.assign({}, o, { internal: internal(o) }); });
        clients = windows;
        var action = intent;
        intent = "refresh";
        if (child && state.phase !== "stopping") {
            var invalid = pairError();
            if (invalid) { stop(invalid); return; }
            var target = state.outputs.find(function(o) { return o.name === state.target; });
            var owned = pid > 0 ? clients.filter(function(c) { return c.pid === pid && c.mapped; }) : [];
            if (owned.some(function(c) { return c.monitor !== target.id; })) {
                stop("Mirror window left the selected destination."); return;
            }
            var mapped = owned.some(function(c) { return c.monitor === target.id && !c.hidden && (c.fullscreen & 2) !== 0; });
            if (mapped) phase("active", state.source + " → " + state.target + " · Click to stop");
            else if (state.phase === "active") stop("Mirror window is no longer fullscreen on the destination.");
            else publish();
            return;
        }
        if (state.phase === "stopping") { publish(); return; }
        if (action === "toggle") {
            if (state.outputs.length < 2) { clear("Two awake, enabled displays are needed.", false); host.inform(state.message); return; }
            var panels = state.outputs.filter(function(o) { return o.internal; });
            var external = state.outputs.filter(function(o) { return !o.internal; });
            if (panels.length === 1 && external.length === 1) {
                state.source = panels[0].name;
                state.target = external[0].name;
                launch();
            } else {
                state.source = panels.length === 1 ? panels[0].name : state.outputs[0].name;
                state.target = state.outputs.find(function(o) { return o.name !== state.source; }).name;
                phase("choosing", "Choose source and destination");
            }
        } else if (action === "launch") launch();
        else if (state.phase === "choosing" && state.outputs.length < 2) {
            clear("Two awake, enabled displays are needed.", false);
            host.inform(state.message);
        } else publish();
    }
    function toggle() {
        if (disposed) return;
        if (child || state.phase === "checking") { stop(); return; }
        if (state.phase === "choosing") { clear(); return; }
        phase("checking", "Checking displays… Click to cancel");
        query("toggle");
    }
    function select(source, target) {
        if (disposed || child || state.phase !== "choosing") return;
        state.source = source;
        state.target = target;
        if (!source || !target || source === target) { state.message = "Choose two different displays."; publish(); return; }
        phase("checking", "Checking selection… Click to cancel");
        query("launch");
    }
    function refresh() {
        if (!disposed && !request && state.phase !== "stopping") query("refresh");
    }
    function started(token, processId) {
        if (disposed || token !== child) return;
        pid = processId;
        if (state.phase === "stopping") host.terminate(child);
        else { request = 0; query("refresh"); }
    }
    function exited(token, code, detail) {
        if (disposed || token !== child) return;
        var stopping = state.phase === "stopping";
        child = 0;
        pid = 0;
        request = ++sequence;
        var message = stopping ? failure : "Mirror exited (" + code + ")." + (detail ? " " + detail : "");
        clear(message, !!message);
    }
    function failed(token) { exited(token, "launch failed", "wl-mirror could not start. Check the executable and dependencies."); }
    function tick() {
        if (state.phase === "starting" && host.now() >= deadline) stop("Mirror did not map fullscreen within 10 seconds.");
        else if (state.phase === "starting") refresh();
    }
    function outputLost(name) {
        if (!disposed && child && (name === state.source || name === state.target)) stop("A selected display was disconnected.");
    }
    function cancel() { if (state.phase === "choosing") { request = ++sequence; clear(); } }
    function dispose() { disposed = true; request = ++sequence; if (child) host.terminate(child); }
    publish();
    return { toggle: toggle, select: select, refresh: refresh, snapshot: snapshot, started: started, exited: exited, failed: failed, tick: tick, cancel: cancel, dispose: dispose, stop: stop, outputLost: outputLost };
}
