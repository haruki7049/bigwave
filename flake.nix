{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    haskell-flake.url = "github:srid/haskell-flake";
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
        inputs.haskell-flake.flakeModule
      ];

      perSystem =
        {
          pkgs,
          lib,
          self',
          ...
        }:
        let
          nativeBuildInputs = [
            pkgs.nil # Nix LSP
          ];
        in
        {
          # Verify the WAV file which sine-wave generates at build time
          checks.sine-wave-output =
            pkgs.runCommand "sine-wave-output" { nativeBuildInputs = [ pkgs.sox ]; }
              ''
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

          treefmt = {
            projectRootFile = ".git/config";

            # Nix
            programs.nixfmt.enable = true;

            # Haskell
            programs.ormolu.enable = true;
            programs.cabal-fmt.enable = true;
            programs.hlint.enable = true;

            # GitHub Actions
            programs.actionlint.enable = true;

            # Markdown
            programs.mdformat.enable = true;
            # Keep the YAML front matter of agent skills (SKILL.md) intact
            programs.mdformat.plugins = ps: [ ps.mdformat-frontmatter ];

            # Shell Scripts
            programs.shfmt.enable = true;
            programs.shellcheck.enable = true;
          };

          haskellProjects.default = {
            basePackages = pkgs.haskell.packages.ghc912;

            devShell = {
              enable = true;
              hoogle = true;

              mkShellArgs = {
                inherit nativeBuildInputs;
              };
            };
          };
        };
    };
}
