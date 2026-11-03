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
            version = "0.1.0";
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
              substituteInPlace "$out/Runtime.js" \
                --replace-fail '"wl-mirror"' '"${pkgs.wl-mirror}/bin/wl-mirror"'
            '';
            meta = {
              description = "Fullscreen capture mirroring for Dux Shell on Hyprland";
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
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.wl-mirror
              pkgs.qt6.qtdeclarative
            ];
          };
        }
      );
    };
}
