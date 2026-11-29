# The tests that apply to each node, built with the node's own nixpkgs, channel
# and system, for `nixverse node check`.
#
# A test applies to a node when the node imports one of its modules or roles,
# which the module system's import graph tells, or when the node's system
# depends on one of its packages, which only the derivation graph can tell. For the latter, this returns the
# packages' derivations and the node's system derivation for the command to
# compare.
{
  lib,
  userFlakePath,
  userLib,
  userTests,
  getUserInputs,
  getUserModules,
  getUserPkgs,
  userNodes,
  nodes,
}:
nodeNames:
map (
  nodeName:
  let
    node = nodes.${nodeName};
    inherit (node)
      os
      channel
      system
      pkgs
      ;
    inherit (node) pkgs' bundles';
    inputs' = getUserInputs {
      inherit system channel os;
      moduleType = os;
    };
    modules' = getUserModules os;
    privateArgs = lib.optionalAttrs (lib.pathExists "${userFlakePath}/private") {
      privatePath = "${userFlakePath}/private";
    };
    # What every configuration built by nixverse gets, minus `nodes`, which
    # NixOS tests use for their own machines.
    specialArgs = {
      lib' = userLib;
      inherit inputs' modules' bundles';
    }
    // privateArgs;
    baseModule =
      { pkgs, ... }:
      {
        _module.args.pkgs' = getUserPkgs channel pkgs;
      };

    # nixpkgs' NixOS VM tests. Returns null for a node that isn't NixOS.
    runNixOSTest =
      test:
      if os != "nixos" then
        null
      else
        pkgs.testers.runNixOSTest {
          imports = [ test ];
          node = { inherit specialArgs; };
          defaults = baseModule;
        };

    # nix-darwin can't boot a VM, so like nix-darwin's own tests, this builds a
    # system and runs the test's `test` script against it as `config.out`.
    # Returns null for a node that isn't nix-darwin.
    runDarwinTest =
      test:
      if os != "darwin" then
        null
      else
        (inputs'.nix-darwin.lib.darwinSystem {
          specialArgs = specialArgs // {
            nodes = userNodes // {
              current = userNodes.${nodeName};
            };
          };
          modules = [
            baseModule
            darwinTestModule
            { nixpkgs.hostPlatform = system; }
            test
          ];
        }).config.system.build.run-test;
    darwinTestModule =
      { config, pkgs, ... }:
      {
        options = {
          test = lib.mkOption {
            type = lib.types.lines;
            description = "Shell script that checks the system built in `config.out`.";
          };
          out = lib.mkOption {
            type = lib.types.package;
            readOnly = true;
          };
        };
        config = {
          out = config.system.build.toplevel;
          system.stateVersion = lib.mkDefault config.system.maxStateVersion;
          system.build.run-test = pkgs.runCommand "darwin-test" { } ''
            set -e
            ${config.test}
            touch $out
          '';
        };
      };

    # What tests get besides nixpkgs' own arguments.
    testArgs = {
      inherit
        pkgs'
        inputs'
        modules'
        bundles'
        ;
      lib' = userLib;
      # The whole node, including its evaluated `config`, so tests can use the
      # node's real settings.
      inherit node;
    };

    # A test is either a NixOS test module, like those in nixpkgs' nixos/tests,
    # which runNixOSTest runs, or a function called like a package that returns
    # a derivation. A module asks for the test framework's arguments, or returns
    # a testScript where a package returns a derivation.
    callTest =
      path:
      let
        test = import path;
        args = lib.functionArgs test;
        called = lib.callPackageWith (
          pkgs
          // testArgs
          // {
            inherit runNixOSTest runDarwinTest;
          }
        ) path { };
        isModule =
          !lib.isFunction test
          || args ? config
          || args ? nodes
          || (lib.isAttrs called && !lib.isDerivation called && called ? testScript);
      in
      if isModule then
        runNixOSTest {
          imports = [ path ];
          _module.args = testArgs;
        }
      else
        called;

    # Every file the node's configuration imports, minus disabled modules.
    importedFiles =
      let
        collect = lib.concatMap (
          module: lib.optionals (!module.disabled) ([ module.file ] ++ collect module.imports)
        );
      in
      # Only compared as paths, and attribute names can't refer to the store.
      lib.genAttrs (map builtins.unsafeDiscardStringContext (collect node.configuration.graph)) (_: true);
    isUsed = path: importedFiles ? ${builtins.unsafeDiscardStringContext path};
    # Where a test's package lives: a bundle, or the packages outside of them.
    packagesOf = package: if package.bundle == null then pkgs' else bundles'.${package.bundle}.pkgs;
    candidates = lib.concatMap (
      test:
      let
        moduleUsed = lib.any isUsed test.modules;
        packages = map (package: (packagesOf package).${package.name}.drvPath) (
          lib.filter (package: packagesOf package ? ${package.name}) test.packages
        );
        drv = callTest test.path;
      in
      lib.optional ((moduleUsed || packages != [ ]) && drv != null) {
        inherit (test) id;
        inherit moduleUsed packages;
        drvPath = drv.drvPath;
      }
    ) userTests;
  in
  {
    node = nodeName;
    tests = candidates;
    # Only needed to look for the packages of tests whose modules aren't used.
    system =
      if lib.all (test: test.moduleUsed) candidates then
        null
      else
        node.config.system.build.toplevel.drvPath;
  }
) nodeNames
