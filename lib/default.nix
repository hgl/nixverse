{
  lib,
  lib',
  self,
}:
let
  internal = import ./internal.nix {
    inherit lib lib';
  };
in
{
  inherit internal;
  load =
    {
      inputs,
      flakePath,
      systems ? lib.systems.flakeExposed,
    }:
    import ./load {
      inherit
        lib
        lib'
        self
        systems
        ;
      rawInputs = inputs;
      # This argument needs to be explicitly passed because of a nix limitation
      # https://github.com/hercules-ci/flake-parts/issues/148
      userFlakePath = flakePath;
    };
}
// internal
