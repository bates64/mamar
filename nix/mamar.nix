# Mamar's website and editor library, and the checks CI runs on them.
{
  lib,
  stdenvNoCC,
  makeRustPlatform,
  fetchurl,
  fetchYarnDeps,
  yarnConfigHook,
  nodejs,
  rustToolchain,
  wasm-pack,
  wasm-bindgen-cli_0_2_100,
  binaryen,
  llvmPackages,
  lld,
  unzip,
  papermario-dx,
}:
let
  rustPlatform = makeRustPlatform {
    cargo = rustToolchain;
    rustc = rustToolchain;
  };
  cargoDeps = rustPlatform.importCargoLock { lockFile = ../Cargo.lock; };

  rustSources = lib.fileset.unions [
    ../Cargo.toml
    ../Cargo.lock
    ../rustfmt.toml
    ../pm64
    ../pm64-typegen
    ../mamar-wasm-bridge
  ];
  webSources = lib.fileset.unions [
    ../package.json
    ../yarn.lock
    ../.eslintrc.json
    ../pm64-typegen
    ../mamar-wasm-bridge
    ../mamar-web
    ../mamar-editor
  ];
  source =
    fileset:
    lib.fileset.toSource {
      root = ../.;
      fileset = lib.fileset.intersection (lib.fileset.gitTracked ../.) fileset;
    };

  # Songs from the game, which the tests decode and encode again.
  testData = fetchurl {
    name = "mamar_test_data.zip";
    url = "https://drive.google.com/uc?export=download&id=1EY_nx_6xtpApgh3qyGivgU0OcpzkKRn0";
    hash = "sha256-IH03ZxAHMJ4QV/UBV+t5MuhJYcob2mJs/HZgbRLi7Cw=";
  };

  # Uses clang without nixpkgs' wrapper, which on ARM adds a -march option that WebAssembly doesn't support.
  audio = stdenvNoCC.mkDerivation {
    name = "mamar-audio";
    src = source ../mamar-audio;
    nativeBuildInputs = [
      llvmPackages.clang-unwrapped
      lld
    ];
    buildPhase = ''
      ln -s ${papermario-dx} papermario-dx
      DX_DIR=papermario-dx sh mamar-audio/build.sh
    '';
    installPhase = "install -Dt $out mamar-audio/build/mamar_audio.wasm";
    dontFixup = true;
  };

  # What the TypeScript imports that's built from Rust and C, at the paths it imports it from.
  generated = stdenvNoCC.mkDerivation {
    name = "mamar-generated";
    src = source rustSources;
    inherit cargoDeps;
    nativeBuildInputs = [
      rustPlatform.cargoSetupHook
      rustToolchain
      llvmPackages.clang
      lld
      wasm-pack
      wasm-bindgen-cli_0_2_100
      binaryen
    ];
    buildPhase = ''
      runHook preBuild
      export HOME=$TMPDIR
      (cd mamar-wasm-bridge && wasm-pack build --mode no-install -t web --out-dir pkg)
      (cd pm64-typegen && cargo run)
      runHook postBuild
    '';
    installPhase = ''
      mkdir -p $out/mamar-wasm-bridge $out/pm64-typegen $out/mamar-audio/build
      cp -r mamar-wasm-bridge/pkg $out/mamar-wasm-bridge
      cp pm64-typegen/pm64.d.ts $out/pm64-typegen
      cp ${audio}/mamar_audio.wasm $out/mamar-audio/build
    '';
    dontFixup = true;
  };

  # Runs `buildPhase` with the npm packages installed and everything the TypeScript imports built.
  buildWeb =
    args:
    stdenvNoCC.mkDerivation (
      {
        src = source webSources;
        yarnOfflineCache = fetchYarnDeps {
          yarnLock = ../yarn.lock;
          hash = "sha256-bc2yrFy+/wN0hRpambDFKc1b0pqcp4gH/tchBxGoDAA=";
        };
        nativeBuildInputs = [
          yarnConfigHook
          nodejs
        ];
        postPatch = ''
          cp -r --no-preserve=mode ${generated}/. .
        '';
        dontFixup = true;
      }
      // args
    );

  checkRust =
    name: command:
    stdenvNoCC.mkDerivation {
      name = "mamar-${name}";
      src = source rustSources;
      inherit cargoDeps;
      nativeBuildInputs = [
        rustPlatform.cargoSetupHook
        rustToolchain
        llvmPackages.clang
        unzip
      ];
      buildPhase = ''
        unzip -q ${testData} -d pm64/tests/bin
        ${command}
      '';
      installPhase = "touch $out";
    };
in
{
  packages = {
    # The website, as a directory of static files to serve.
    site = buildWeb {
      name = "mamar-site";
      buildPhase = "yarn --offline --cwd mamar-web vite build";
      installPhase = "cp -r mamar-web/dist $out";
    };

    # The mamar-editor npm package, as a tarball.
    editor = buildWeb {
      name = "mamar-editor.tgz";
      buildPhase = ''
        cd mamar-editor
        yarn --offline vite build
        yarn --offline tsc -p tsconfig.json
      '';
      installPhase = ''
        export HOME=$TMPDIR
        npm pack --ignore-scripts
        cp mamar-editor-*.tgz $out
      '';
    };
  };

  checks = {
    tests = checkRust "tests" "cargo test --no-fail-fast";
    rustfmt = checkRust "rustfmt" "cargo fmt --all --check";
    clippy = checkRust "clippy" "cargo clippy --all-features -- --deny warnings";
    lint = buildWeb {
      name = "mamar-lint";
      buildPhase = "yarn --offline --cwd mamar-web lint";
      installPhase = "touch $out";
    };
  };
}
