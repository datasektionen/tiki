{
  description = "A Nix-flake-based Elixir development environment for Tiki";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix.url = "github:numtide/treefmt-nix";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {

      imports = [ inputs.treefmt-nix.flakeModule ];

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      flake = {
        # Keep in step with .tool-versions (used by CI and the Docker builds). nixpkgs
        # carries the latest patch release of each, so OTP may be a patch ahead of prod.
        overlays.default = final: prev: {
          erlang = final.beam28Packages.erlang;
          elixir = final.beam28Packages.elixir_1_19;
        };
      };

      perSystem =
        {
          config,
          pkgs,
          system,
          ...
        }:
        {
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = [ inputs.self.overlays.default ];
          };

          treefmt = {
            programs.nixfmt.enable = true;
            programs.mix-format = {
              enable = true;
              package = pkgs.elixir;
            };
            programs.prettier.enable = true;
          };

          devShells.default = pkgs.mkShellNoCC {
            packages =
              with pkgs;
              [
                erlang
                elixir
                git
                nodejs_22
                stripe-cli
                config.formatter
              ]
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                inotify-tools
                libnotify
              ]
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
                terminal-notifier
              ];
          };
        };
    };
}
