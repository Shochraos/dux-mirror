# AGENTS.md

Dux Mirror is a Dux Shell 2.x Control Center plugin that toggles Hyprland's native output mirroring. It is plain QML and JavaScript loaded by Dux at runtime; nothing is compiled.

## Repository structure

- `plugin.json` is the Dux plugin manifest (a composite plugin with a daemon and a Control Center widget).
- `MirrorLogic.js` is the state engine. It holds all policy (pair choice, phases, timeouts, name validation) and performs no I/O. Keep QML and process code out of it.
- `MirrorDaemon.qml` performs all I/O: `hyprctl monitors all -j`, `hyprctl eval` and `hyprctl reload` through Quickshell `Process`, Hyprland event handling and alerts.
- `MirrorPicker.qml` is the source and destination dialog; `MirrorTile.qml` is the Control Center tile.
- `Runtime.js` names the `hyprctl` executable.
- `flake.nix` provides the plugin package and the development shell.

## Environment

- Enter the development shell with direnv (`.envrc` uses `use flake`) or `nix develop`. It provides the Qt QML tools and a project-local `nix` wrapper.
- Build on `nix-workspace`, where the project is mounted at `/projects/dux-mirror`.

## Development and verification

- `nix build` in the project root builds the package and copies it into an ordinary `result/` directory. It prints nothing on success. The wrapper always builds with `--no-link` and refuses `-o`/`--out-link`; do not create `result` symlinks.
- `qmlformat FILE.qml` checks QML syntax. `qmllint` cannot resolve the Dux imports (`qs.*`) outside the shell, so judge only its other findings.
- There is no committed test suite. Exercise `MirrorLogic.js` with a temporary Node script in `.hermes/` that loads the file into a `vm` context and feeds it fake monitor snapshots. Do not commit that script.
- Live behaviour (mirroring, reload, hotplug) needs a real Hyprland session with the Lua config. Test it there before claiming it works.

## Rules

- Build every `hyprctl` call as an argument list. Never run commands through a shell.
- Validate output names before they go into a Lua snippet for `hyprctl eval`.
- Stopping a mirror reloads the Hyprland config. Do not replace that with editing a single runtime monitor rule, because Dux writes its own monitor rules (possibly keyed by `desc:`) to `hypr/dms/outputs.lua`.
- Read `hyprctl` output only after both the process has exited and the output stream has finished.
- Keep `/.hermes/` ignored and untracked; it holds local notes, plans and scratch scripts.
- Keep the README short and aimed at users of the plugin.
