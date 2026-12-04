{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    flake-compat.url = "github:edolstra/flake-compat";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      imports = [
        inputs.treefmt-nix.flakeModule
      ];

      perSystem =
        {
          pkgs,
          lib,
          self',
          ...
        }:
        let
          haskellPackages = pkgs.haskellPackages.extend (
            final: _: {
              bigwave = final.callCabal2nix "bigwave" ./packages/bigwave { };
              bigwave-wav = final.callCabal2nix "bigwave-wav" ./packages/bigwave-wav { };
              sine-wave = final.callCabal2nix "sine-wave" ./packages/example-sine-wave { };
            }
          );

          nativeBuildInputs = [
            pkgs.nil # Nix LSP
            pkgs.haskellPackages.cabal-install # Cabal build tool for Haskell
            pkgs.haskellPackages.haskell-language-server # Haskell LSP
          ];

          buildInputs = [ ];
        in
        {
          packages = {
            inherit (haskellPackages) bigwave bigwave-wav sine-wave;
            default = haskellPackages.bigwave;
          };

          # Build every package, run its test suite, and verify the WAV file which
          # sine-wave generates at build time.
          checks =
            lib.mapAttrs' (n: v: lib.nameValuePair "build-${n}" v) (removeAttrs self'.packages [ "default" ])
            // {
              sine-wave-output = pkgs.runCommand "sine-wave-output" { nativeBuildInputs = [ pkgs.sox ]; } ''
                wav=$(find ${self'.packages.sine-wave}/share -name sample.wav)
                test "$(soxi -r "$wav")" = 44100
                test "$(soxi -c "$wav")" = 1
                test "$(soxi -b "$wav")" = 16
                test "$(soxi -s "$wav")" = 44100
                sox "$wav" -n stat 2> stat.txt
                cat stat.txt
                grep -Eq '^Maximum amplitude: +0\.7499' stat.txt
                grep -Eq '^Rough +frequency: +(439|440)$' stat.txt
                touch $out
              '';
            };

          treefmt = {
            projectRootFile = ".git/config";

            # Nix
            programs.nixfmt.enable = true;

            # Haskell
            programs.ormolu.enable = true;
            programs.cabal-gild.enable = true;

            # GitHub Actions
            programs.actionlint.enable = true;

            # Markdown
            programs.mdformat.enable = true;

            # Shell Scripts
            programs.shfmt.enable = true;
            programs.shellcheck.enable = true;
          };

          devShells.default = haskellPackages.shellFor {
            packages = hpkgs: [
              hpkgs.bigwave
              hpkgs.bigwave-wav
              hpkgs.sine-wave
            ];

            inherit nativeBuildInputs buildInputs;
          };
        };
    };
}
