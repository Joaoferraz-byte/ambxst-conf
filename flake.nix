{
  description = "Declarative Ambxst integration for Livara";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    ambxst.url = "github:Axenide/Ambxst/1.4.2";
    ambxst.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ self, nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f {
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
      });

      mkAmbxstPackage = { pkgs, system }:
        let
          lib = pkgs.lib;
          packageLib = lib // {
            # The upstream package calls lib.cleanSource on `self`. When self
            # is applyPatches output, the normal helper performs IFD during
            # NixOS evaluation. The package only needs the source path here;
            # the derivation itself can consume the patched source directly.
            cleanSource = source: source;
          };
          patchedSource = pkgs.applyPatches {
            name = "ambxst-livara-ui-visibility";
            src = inputs.ambxst;
            patches = [
              ./patches/livara-ui-visibility.patch
              ./patches/livara-instant-search.patch
              ./patches/livara-gamemode-niri.patch
              ./patches/livara-launcher-clipboard-fixes.patch
            ];
          };
        in import "${inputs.ambxst}/nix/packages/default.nix" {
          inherit pkgs system;
          lib = packageLib;
          self = patchedSource;
          axctl = inputs.ambxst.inputs.axctl;
          version = lib.removeSuffix "\n" (builtins.readFile "${inputs.ambxst}/version");
        };

      packages = forAllSystems ({ pkgs }: {
        default = mkAmbxstPackage {
          inherit pkgs;
          system = pkgs.stdenv.hostPlatform.system;
        };
      });
    in {
      inherit packages;

      homeModules.default = { config, lib, pkgs, ... }:
        let
          ambxstPackage = packages.${pkgs.stdenv.hostPlatform.system}.default;
        in {
          home.packages = [ ambxstPackage ];

          # Ambxst owns these mutable runtime paths. Home Manager only creates
          # their parents and applies the user's visibility policy below.
          home.activation.ambxstRuntimeDirectories = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            $DRY_RUN_CMD mkdir -p \
              "${config.home.homeDirectory}/.cache/ambxst" \
              "${config.home.homeDirectory}/.config/ambxst" \
              "${config.home.homeDirectory}/.config/niri"
          '';

        };

      checks = forAllSystems ({ pkgs }: {
        integration-contract = pkgs.runCommand "ambxst-integration-contract" {
          nativeBuildInputs = [ pkgs.git pkgs.patch pkgs.gnugrep ];
        } ''
          cp -R --no-preserve=mode ${inputs.ambxst}/. source
          chmod -R u+w source
          cd source
          patch --batch --forward -p1 < ${./patches/livara-ui-visibility.patch}
          patch --batch --forward -p1 < ${./patches/livara-instant-search.patch}
          patch --batch --forward -p1 < ${./patches/livara-gamemode-niri.patch}
          patch --batch --forward -p1 < ${./patches/livara-launcher-clipboard-fixes.patch}
          grep -Fq 'active: false' modules/bar/BarContent.qml
          grep -Fq 'AxctlBackend.applicationsReady' modules/services/AppSearch.qml
          grep -Fq 'gamemode.generated.kdl' modules/services/CompositorConfig.qml
          grep -Fq 'Layout.alignment: Qt.AlignVCenter' modules/widgets/launcher/LauncherView.qml
          grep -Fq 'handleTabNavigation: true' modules/widgets/dashboard/clipboard/ClipboardTab.qml
          grep -Fq 'nm-applet' modules/bar/systray/SysTray.qml
          grep -Fq 'com.github.wwmm.easyeffects' modules/bar/systray/SysTray.qml
          ! grep -Fq 'vesktop' modules/bar/systray/SysTray.qml
          ! grep -Fq 'bitwarden' modules/bar/systray/SysTray.qml
          touch $out
        '';
      });
    };
}
