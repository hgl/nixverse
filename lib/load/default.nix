{
  lib,
  lib',
  self,
  rawInputs,
  userFlakePath,
  systems,
}:
let
  userFlake =
    rawInputs.self or (throw ''
      When loading nixverse, you must pass all the flake output arguments,
      and not just `self.inputs`.

      For example:

          outputs =
            inputs@{ nixverse, ... }:
            nixverse.lib.load {
              inherit inputs;
              flakePath = ./.;
            };

      To avoid an infinite recursion, *DO NOT* pass `self.inputs` and
      *DO NOT* pass `inherit (self) inputs`, but pass the output function
      arguments as `inputs` like above.
    '');
  inputs = lib.mapAttrs (
    name: input:
    let
      homeModules = input.homeManagerModules or input.homeModules or null;
    in
    lib.removeAttrs input [
      "homeManagerModules"
    ]
    // lib.optionalAttrs (homeModules != null) {
      inherit homeModules;
    }
  ) (lib.removeAttrs rawInputs [ "self" ]);
  userLib = import ./userLib.nix {
    inherit
      lib
      lib'
      inputs
      userFlakePath
      ;
  };
  getUserInputs = import ./getUserInputs.nix {
    inherit
      lib
      inputs
      ;
  };
  userBundleNames =
    let
      getBundleNames =
        dir:
        lib.optionals (lib.pathExists dir) (
          lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir))
        );
    in
    lib.unique (
      getBundleNames "${userFlakePath}/private/bundles" ++ getBundleNames "${userFlakePath}/bundles"
    );
  genUserPathAttrs = import ./genUserPathAttrs.nix {
    inherit
      lib
      lib'
      userFlakePath
      userBundleNames
      ;
  };
  getUserPkgs = import ./getUserPkgs.nix {
    inherit
      lib
      self
      userLib
      genUserPathAttrs
      ;
  };
  # The custom modules, by type (`nixos`, `darwin` or `home`).
  userModules = import ./userModules.nix {
    inherit
      lib
      userFlakePath
      genUserPathAttrs
      ;
  };
  userServices = import ./userServices.nix {
    inherit
      lib
      inputs
      userLib
      genUserPathAttrs
      ;
  };
  # The artifacts, for a nixpkgs and its inputs.
  getUserArtifacts = import ./getUserArtifacts.nix {
    inherit
      lib
      userFlakePath
      userBundleNames
      userLib
      getUserPkgs
      ;
  };
  getUserTests = import ./getUserTests.nix {
    inherit
      lib
      lib'
      userFlakePath
      userBundleNames
      userLib
      userModules
      userServices
      getUserPkgs
      ;
  };
  userNodes = import ./userNodes.nix {
    inherit
      lib
      lib'
      userFlakePath
      userLib
      getUserInputs
      userModules
      getUserPkgs
      userServices
      getUserArtifacts
      ;
  };
  userOutputs = import ./userOutputs.nix {
    inherit
      lib
      lib'
      self
      inputs
      userFlake
      userFlakePath
      userLib
      getUserInputs
      getUserPkgs
      getUserTests
      systems
      userNodes
      getUserArtifacts
      ;
  };
in
assert lib.assertMsg (
  inputs ? nixpkgs-unstable
) "Missing the required flake input nixpkgs-unstable";
userOutputs
