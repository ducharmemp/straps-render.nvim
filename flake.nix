{
  description = "Checks for straps-render.nvim";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/3ec636362e1816bc2f0888fa0fa2c69f1bc9e504";
  inputs.straps.url = "github:ducharmemp/straps";
  inputs.straps.inputs.nixpkgs.follows = "nixpkgs";
  outputs = { self, nixpkgs, straps }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      each = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in {
      checks = each (pkgs: {
        tests = pkgs.runCommand "straps-render-tests" { nativeBuildInputs = [ pkgs.neovim ]; } ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"
          ln -s ${straps.packages.${pkgs.stdenv.hostPlatform.system}.default} straps
          ln -s ${self} straps-render.nvim
          nvim --headless -u NONE -l straps-render.nvim/tests/run.lua
          touch "$out"
        '';
      });
    };
}
