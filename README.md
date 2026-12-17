# Dux Mirror

## Summary

Dux Mirror adds a **Mirror** toggle to Dux Shell's Control Center on Hyprland.
It uses Hyprland's native output mirroring. The source display stays your
normal desktop at its own resolution and aspect ratio. The destination shows an
exact copy of it.

On a laptop with a projector, the projector is the source and the laptop panel
shows the copy. The audience gets a full picture. If the two screens have
different shapes (say 16:9 and 16:10), Hyprland adds black bars on the laptop
panel and never stretches the image.

## Installation

Requirements:

- Dux Shell 2.x
- Hyprland with the Lua config (`hyprland.lua`), because the plugin uses
  `hyprctl eval`
- `hyprctl` on the shell's PATH

With Nix, use the flake's `packages.<system>.default` output as the plugin
source, for example as a Dux/Home Manager plugin `src`.

Without Nix, copy `LICENSE`, `plugin.json` and all `.qml` and `.js` files into
a `duxMirror` directory in Dux's plugin directory, then enable the plugin in
Dux.

## Usage

Add **Mirror** to Control Center in Dux's widget editor, then click it.

- With one internal panel and one external display, the click starts right
  away. The external display is the source and the panel mirrors it.
- With any other combination, a picker asks for the source and the destination.
- When a mirror is on, clicking the tile turns it off.

While mirroring:

- Workspaces from the destination move to another display. They can stay
  there after the mirror ends.
- The mouse cursor on the source is drawn in software.
- Unplugging either display ends the mirror. Plugging it back in does not
  restart it.

Turning the mirror off runs `hyprctl reload`. That reload also resets any
other settings you changed at runtime with `hyprctl` and did not save to your
config. A mirror set in your display configuration stays on, and the tile
reports that. Change those mirrors in display settings instead.

The tile shows any native mirror, including one that was already on when the
shell started. Disabling the plugin does not end a running mirror. Click the
tile first, or run `hyprctl reload`.

## Architecture

- `MirrorLogic.js` is the state engine. It reads Hyprland monitor snapshots,
  picks the display pair, and decides when to start, stop or report an error.
  It does no I/O itself.
- `MirrorDaemon.qml` does the I/O. It runs `hyprctl monitors all -j`,
  `hyprctl eval` and `hyprctl reload` as separate argument lists, never through
  a shell, and passes the results to the engine. Monitor events from Hyprland
  trigger a new snapshot. While idle there is no polling.
- `MirrorPicker.qml` is the source and destination dialog. `MirrorTile.qml` is
  the Control Center tile.

To start a mirror, the plugin adds this runtime rule:
`hl.monitor({ output = "DESTINATION", mirror = "SOURCE" })`. It refuses
display names with characters other than letters, digits, `.`, `_` and `-`.
Stopping reloads the config so that every configured monitor rule comes back
exactly as written, including rules Dux writes to `hypr/dms/outputs.lua`.

## License

This plugin is licensed under the [MIT License](LICENSE).
