{
  description = "AgyClient desktop app and development shell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (pkgs) lib flutter350;
      version = (builtins.fromTOML (builtins.readFile ./rust/Cargo.toml)).package.version;
      libraries = with pkgs; [ gtk3 libx11 libxi ];
      core = pkgs.rustPlatform.buildRustPackage {
        pname = "agy-core";
        inherit version;
        src = ./rust;
        cargoLock.lockFile = ./rust/Cargo.lock;
        postInstall = ''
          test -s "$out/lib/libagy_core.so"
        '';
      };
    in {
      packages.${system} = {
        inherit core;
        default = flutter350.buildFlutterApplication {
          pname = "agyclient";
          inherit version;
          src = ./.;
          pubspecLock = lib.importJSON ./nix/pubspec.lock.json;
          buildInputs = libraries;
          nativeBuildInputs = [ pkgs.clang ];
          runtimeDependencies = [ pkgs.libglvnd ];
          preBuild = ''
            mkdir -p rust/target/release
            cp ${core}/lib/libagy_core.so rust/target/release/
          '';
          postInstall = ''
            test -x "$out/bin/agy_client"
            test -s "$out/app/agyclient/lib/libagy_core.so"
          '';
          extraWrapProgramArgs = [
            "--suffix" "PATH" ":" (lib.makeBinPath [ pkgs.git pkgs.xdg-utils ])
          ];
          meta.mainProgram = "agy_client";
        };
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          flutter350 clang cmake ninja pkg-config
          cargo rustc clippy rustfmt git
        ];
        buildInputs = libraries;
        LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.libglvnd ];
      };
    };
}
