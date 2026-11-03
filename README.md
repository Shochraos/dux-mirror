# Dux Mirror

A Control Center toggle for Dux Shell 2.x on Hyprland. It starts one
[wl-mirror](https://github.com/Ferdi265/wl-mirror) client, fullscreen on a
selected destination, capturing a different source display.

This is **capture-window mirroring**, not native output mirroring. The
extended desktop remains underneath the window. Stop closes the owned window;
it does not restore or rewrite monitor rules because it never changes them.
Aspect ratio, output scaling and transforms use wl-mirror's defaults. Native
HDR fidelity is not guaranteed. Applications, compositor overlays and capture
permissions can affect the image. A running, mapped client does not prove that
captured pixels are correct.

## Use

Enable the plugin and add **Mirror** to Control Center in Dux's widget editor.
The tile remains available even when there are fewer than two usable displays.

- Click while starting or active to stop directly, including on compact tiles.
- With one usable internal panel and one usable external display, click to
  mirror internal to external without a picker.
- With multiple external displays, multiple internal panels, or no internal
  panel, choose one source and one distinct destination. Any usable display
  can be the source, including an external display on a desktop.
- With fewer than two usable outputs, the click reports what is missing and
  does not open an empty picker.

Usable means enabled, awake (DPMS on), nonzero-sized and not already a native
mirror output. Internal panels are identified by eDP, LVDS or DSI connector
type or prefix, or an explicit internal metadata flag, not a particular
connector number. The destination list excludes the source. Both names are
checked again against a fresh Hyprland response before launch.

The selected pair stays fixed until Stop. New outputs do not join. Losing,
disabling or sleeping either selected display stops the client without choosing
a replacement. Moving the mirror away from its destination, closing it or
leaving fullscreen also stops it. A mapped mirror on the source is rejected to
avoid capture feedback; moving this plugin's window onto the source triggers
Stop when observed. This is reactive protection, not a compositor-enforced ban
on moving windows.

The active highlight requires the owned process PID to be observed as a mapped,
non-hidden, fullscreen Hyprland client on the selected destination. The subtitle
is always "Mirroring" or "Not mirroring". Errors appear directly in Dux's red
error alert, without expandable details; the standard alert lasts five seconds.
All tile instances share the single daemon; opening a picker is not an active
mirror. There is no persisted enabled flag and no automatic restart after an
error or output change.

Changing the destination's active workspace may hide the capture window while
the plugin remains active; active does not require the mirror's workspace to be
visible. Clicking the tile still stops the owned mirror.

## Dependencies and installation

The ordinary plugin directory needs Dux Shell 2.x with the composite daemon API,
Hyprland, `hyprctl` and `wl-mirror` on the shell's PATH. It is not installed by
opening this repository or by entering its development shell.

For a manual installation, copy `LICENSE` and the runtime files (`plugin.json`,
the QML and JavaScript files) to the `duxMirror` directory under Dux's plugin directory,
then enable it through Dux. See the installed Dux version's plugin documentation
for the plugin directory and enable/add-widget steps. Do not run the QML daemon
as a second standalone shell alongside the installed plugin.

The flake exports `packages.<system>.default` and
`devShells.<system>.default` for x86_64-linux and aarch64-linux. The package output
is a plugin directory suitable for a Dux/Home Manager plugin `src`; its
`Runtime.js` uses the package's wl-mirror store path. It still uses the running
session's `hyprctl` on PATH rather than pulling a second compositor into the
closure. No source checkout path is embedded. The development shell supplies
wl-mirror and Qt QML tools. `.envrc` uses this shell; allowing it may realize
packages. Neither Nix nor direnv is required for ordinary use.

The nixpkgs input follows `nixos-unstable`; no lock is supplied yet. Pin it with
`nix flake lock` before a reproducible deployment, or follow your configuration's
existing nixpkgs input. Building and installing are separate from source checks.

## Runtime boundaries

The daemon uses Quickshell's managed `Process` with separate argv entries:
`wl-mirror --fullscreen-output TARGET -- SOURCE`. The `--` protects source
names beginning with a dash. Output names are never interpolated into a shell.
Only its own child receives SIGTERM, followed by SIGKILL after 1.5 seconds if
needed. Normal plugin unload destroys its managed child; the inspected
Quickshell implementation kills children when their Process objects are
destroyed. Abrupt shell crashes or SIGKILL cleanup are not guaranteed here.
Unrelated wl-mirror processes are never terminated.

Hyprland raw events and monitor-list changes trigger debounced read-only
`hyprctl monitors all -j` and `hyprctl clients -j` queries. Startup is checked
every 500 ms for at most 10 seconds. While active or choosing, a 5-second safety
check catches DPMS and usability changes that may lack an event. Queries have
a 3-second timeout and fail closed for an owned mirror. Stale query/process
callbacks cannot restart a cancelled operation. There is no standalone socket
listener and no background polling while idle.

This plugin does not modify output rules, modes, scale, positions, profiles,
workspace assignments, window rules or shell/compositor configuration. The
compositor may focus or place the new fullscreen client according to its
ordinary policy. Stop leaves that policy and the extended desktop in place.

## Verification status

Initial verification uses isolated QML/JavaScript fixtures with fake compositor
responses and a harmless process in place of wl-mirror. No live capture or
mirror is started. Nix checks are syntax and evaluation only, not package
builds. Before deployment, test real capture, destination placement, permissions,
scale/rotation, hotplug and Stop in the intended session. The plugin has not been
live-tested.

## License

This plugin is licensed under the [MIT License](LICENSE).
wl-mirror is a separate GPL-3.0-or-later dependency and retains its own license.
