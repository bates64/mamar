{
  description = "Paper Mario music editor";
  inputs = {
    flake-schemas.url = "https://flakehub.com/f/DeterminateSystems/flake-schemas/*.tar.gz";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # mamar-audio builds the game's audio engine from its source.
    papermario-dx = {
      url = "git+https://tangled.org/starhaven.dev/papermario-dx?shallow=1";
      flake = false;
    };
  };
  outputs =
    {
      self,
      flake-schemas,
      nixpkgs,
      rust-overlay,
      papermario-dx,
    }:
    let
      overlays = [
        rust-overlay.overlays.default
        (final: prev: {
          rustToolchain = final.rust-bin.nightly.latest.default.override {
            targets = [ "wasm32-unknown-unknown" ];
            extensions = [ "rust-src" ];
          };
        })
      ];
      supportedSystems = [
        "x86_64-linux"
        "aarch64-darwin"
        "aarch64-linux"
      ];
      forEachSupportedSystem =
        f:
        nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            pkgs = import nixpkgs { inherit overlays system; };
          }
        );
      mamar = forEachSupportedSystem ({ pkgs }: pkgs.callPackage ./nix/mamar.nix { inherit papermario-dx; });
    in
    {
      schemas = flake-schemas.schemas;
      devShells = forEachSupportedSystem (
        { pkgs }:
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              nodejs
              yarn
              rustToolchain
              cargo-bloat
              cargo-edit
              cargo-outdated
              cargo-udeps
              cargo-watch
              rust-analyzer
              nixpkgs-fmt
              wasm-pack
              llvmPackages.clang
              lld
            ];
            env = {
              RUST_BACKTRACE = "1";
            };
            shellHook = "yarn install";
          };
        }
      );
      formatter = forEachSupportedSystem ({ pkgs }: pkgs.nixpkgs-fmt);
      packages = nixpkgs.lib.mapAttrs (_: m: m.packages) mamar;
      checks = nixpkgs.lib.mapAttrs (_: m: m.checks) mamar;
    };
}
