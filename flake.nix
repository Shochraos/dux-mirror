{
  description = "Dux Mirror Control Center plugin";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.stdenvNoCC.mkDerivation {
            pname = "dux-mirror";
            version = "0.2.0";
            src = nixpkgs.lib.cleanSourceWith {
              src = self;
              filter =
                path: type:
                type == "directory"
                || builtins.elem (baseNameOf path) [
                  "plugin.json"
                  "MirrorDaemon.qml"
                  "MirrorTile.qml"
                  "MirrorPicker.qml"
                  "MirrorLogic.js"
                  "Runtime.js"
                  "README.md"
                  "LICENSE"
                ];
            };
            dontBuild = true;
            installPhase = ''
              mkdir -p "$out"
              cp plugin.json *.qml *.js README.md LICENSE "$out/"
            '';
            meta = {
              description = "Native Hyprland display mirroring for Dux Shell";
              homepage = "https://github.com/Shochraos/dux-mirror";
              license = nixpkgs.lib.licenses.mit;
              platforms = systems;
            };
          };
        }
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          coreutils = "${pkgs.coreutils}/bin";
          # Builds never create store symlinks (they break on SMB shares). A plain
          # `nix build` in the project root copies the plugin into ./result/.
          nixWrapper = pkgs.writeShellScriptBin "nix" ''
            set -euo pipefail
            host_nix=
            while IFS= read -r candidate; do
              if [[ ! "$candidate" -ef "$0" ]]; then
                host_nix=$candidate
                break
              fi
            done < <(type -aP nix)
            if [[ -z "$host_nix" ]]; then
              printf 'nix wrapper: no host nix executable on PATH\n' >&2
              exit 127
            fi

            if [[ "''${1-}" != build ]]; then
              exec "$host_nix" "$@"
            fi
            shift
            if [[ $# -gt 0 || -z "''${DUX_MIRROR_ROOT-}" || ! "$PWD" -ef "$DUX_MIRROR_ROOT" ]]; then
              exec "$host_nix" build --no-link "$@"
            fi

            output=$("$host_nix" build --no-link --print-out-paths --quiet --option warn-dirty false)
            if [[ ! -d "$output" ]]; then
              printf 'nix wrapper: expected one directory output, got: %s\n' "$output" >&2
              exit 1
            fi
            ${coreutils}/rm -rf -- result
            ${coreutils}/cp -R --no-preserve=mode,ownership -- "$output" result
          '';
        in
        {
          default = pkgs.mkShellNoCC {
            packages = [
              nixWrapper
              pkgs.qt6.qtdeclarative
            ];
            shellHook = ''
              export DUX_MIRROR_ROOT=$PWD
            '';
          };
        }
      );
    };
}
