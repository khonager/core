{
  description = "Core desktop build environment";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      desktop =
        extras:
        pkgs.mkShell {
          packages =
            with pkgs;
            [
              (flutterPackages.v3_50.override {
                supportedTargetFlutterPlatforms = [
                  "universal"
                  "linux"
                ];
              })
              clang
              cmake
              ninja
              pkg-config
              gtk3
              libsecret
            ]
            ++ extras;
        };
    in
    {
      packages.${system}.godot = pkgs.godot_4;
      devShells.${system} = {
        default = desktop [ ];
        trans = desktop (
          with pkgs;
          [
            geoclue2
            rustup
          ]
        );
        trace = desktop (
          with pkgs;
          [
            rustup
            patchelf
          ]
        );
        dreamcord = desktop (
          with pkgs.gst_all_1;
          [
            gstreamer
            gst-plugins-base
            gst-plugins-good
            gst-plugins-bad
            gst-plugins-ugly
          ]
        );
        majika = desktop [ pkgs.zlib ];
      };
    };
}
