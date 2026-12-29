# The tests in `tests` directories next to packages, modules, services and
# bundles, in the flake and its private directory, as a system's flake checks:
#
#   pkgs/<name>/tests/<test>.nix                 (also in bundles)
#   modules/<type>/<name>/tests/<test>.nix       (also in bundles)
#   services/<name>/tests/<test>.nix             (also in bundles)
#   bundles/<bundle>/tests/<test>.nix
#
# A test may also be a directory with a default.nix. Each check is named after
# what the test belongs to, like pkgs/<name>/<test>, or
# bundles/<bundle>/pkgs/<name>/<test> in a bundle.
#
# Every test is built for every system with the flake's unstable nixpkgs, apart
# from those that don't apply to it: NixOS VM tests on nix-darwin, nix-darwin
# tests on NixOS, and a package's tests where the package isn't available.
# Tests don't get any of the flake's nodes: they test what they belong to on
# their own. The machines of a NixOS test get `my.nodes` like a host's, made
# of the test's machines instead (see mkNodes).
{
  lib,
  lib',
  userFlakePath,
  userBundleNames,
  userLib,
  userModules,
  userServices,
  getUserPkgs,
}:
let
  mkNodes = import ./mkNodes.nix {
    inherit
      lib
      lib'
      userServices
      userModules
      ;
  };
  moduleTypes = [
    "os"
    "nixos"
    "darwin"
  ];
  roots = [
    userFlakePath
    "${userFlakePath}/private"
  ];

  testsIn = dir: lib.mapAttrs (_: paths: lib.head paths) (lib'.genImportPathAttrs [ "${dir}/tests" ]);

  # Each test records the name of the package it's of, if it is, to skip the
  # systems the package isn't available on.
  mkTests =
    {
      prefix,
      dir,
      package ? null,
    }:
    lib.mapAttrsToList (testName: path: {
      id = "${prefix}/${testName}";
      inherit path package;
    }) (testsIn dir);

  subdirs =
    dir:
    lib.optionals (lib.pathExists dir) (
      lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir))
    );

  # The tests of the packages and modules in a directory, which is a root or a
  # bundle in it.
  packageTests =
    { dir, prefix }:
    lib.concatMap (
      name:
      mkTests {
        prefix = "${prefix}pkgs/${name}";
        dir = "${dir}/pkgs/${name}";
        package = name;
      }
    ) (subdirs "${dir}/pkgs");
  moduleTests =
    { dir, prefix, ... }:
    lib.concatMap (
      type:
      lib.concatMap (
        name:
        mkTests {
          prefix = "${prefix}modules/${type}/${name}";
          dir = "${dir}/modules/${type}/${name}";
        }
      ) (subdirs "${dir}/modules/${type}")
    ) moduleTypes;
  # The tests of the services in a directory, which is a root or a bundle in
  # it.
  serviceTests =
    { dir, prefix, ... }:
    lib.concatMap (
      name:
      mkTests {
        prefix = "${prefix}services/${name}";
        dir = "${dir}/services/${name}";
      }
    ) (subdirs "${dir}/services");

  rootTests = lib.concatMap (
    dir:
    let
      source = {
        inherit dir;
        prefix = "";
      };
    in
    packageTests source ++ moduleTests source ++ serviceTests source
  ) roots;

  bundleTests = lib.concatMap (
    bundleName:
    lib.concatMap (
      dir:
      let
        source = {
          inherit dir;
          prefix = "bundles/${bundleName}/";
        };
      in
      packageTests source
      ++ moduleTests source
      ++ serviceTests source
      ++ mkTests {
        prefix = "bundles/${bundleName}";
        inherit dir;
      }
    ) (map (root: "${root}/bundles/${bundleName}") roots)
  ) userBundleNames;

  tests = rootTests ++ bundleTests;
  testsById = lib.groupBy (test: test.id) tests;
  duplicates = lib.filterAttrs (_: tests: lib.length tests > 1) testsById;
  duplicate = lib.head (lib.attrValues duplicates);
  relative = path: lib.removePrefix "${userFlakePath}/" path;
in
assert lib.assertMsg (duplicates == { })
  "Test `${(lib.head duplicate).id}` exists in both `${relative (lib.elemAt duplicate 0).path}` and `${relative (lib.elemAt duplicate 1).path}`";
{
  system,
  os,
  pkgs,
  inputs',
}:
let
  # What tests get as `my`: a host's, minus `nodes`, with the packages built
  # with the tests' nixpkgs.
  my = {
    lib = userLib;
    pkgs = getUserPkgs {
      inherit pkgs;
      inherit inputs';
    };
    inherit inputs';
    modules = userModules.${os};
    services = userServices;
  }
  // lib.optionalAttrs (lib.pathExists "${userFlakePath}/private") {
    privatePath = "${userFlakePath}/private";
  };
  # What every configuration built by nixverse gets. A configuration gets its
  # own `my`, like a host: the packages built with its own nixpkgs, and for
  # the machines of a NixOS test, `nodes` from the test.
  specialArgs = {
    inherit my;
  };

  # nixpkgs' NixOS VM tests, for a test in `dir`. Returns null on nix-darwin.
  runNixOSTest =
    dir: test:
    if os != "nixos" then
      null
    else
      pkgs.testers.runNixOSTest {
        imports = [
          test
          (machinesModule dir)
        ];
        node = { inherit specialArgs; };
      };

  # Gives a NixOS test's machines `my.nodes` like a host's, with the machines
  # as the hosts: their configurations, and their files in the test's
  # nodes/<machine> directory, if it's a directory.
  #
  # The machines' module graphs, which tell what they import, aren't in what
  # the test framework gives as `nodes`, which only has their configurations,
  # but in the evaluation of each, which the `nodes` option keeps in its
  # valueMeta.
  #
  # `my` has to resolve imports, so it's a special argument, but the test
  # framework gives all machines the same ones. Each machine is a submodule
  # of one type, so that type is replaced with one that merges a machine like
  # the original does, with the machine's own `my` among its special
  # arguments.
  machinesModule =
    dir:
    { config, options, ... }:
    let
      machineNodes = mkNodes {
        hosts = lib.mapAttrs (
          name: machine:
          {
            inherit name;
            type = "host";
            config = machine;
          }
          // lib.optionalAttrs (dir != null) {
            path = "${dir}/nodes/${name}";
            privatePath = "${dir}/nodes/${name}";
          }
        ) config.nodes;
        graphs = lib.mapAttrs (_: meta: meta.configuration.graph) options.nodes.valueMeta.attrs;
      };
      perMachine =
        type:
        let
          inherit (type.functor) payload;
        in
        type
        // {
          # Declaring an option makes its type anew from its submodules.
          substSubModules = modules: perMachine (type.substSubModules modules);
          merge = {
            __functor =
              self: loc: defs:
              (self.v2 { inherit loc defs; }).value;
            v2 =
              { loc, defs }@args:
              let
                name = lib.last loc;
                merged =
                  (lib.types.submoduleWith (
                    payload
                    // {
                      specialArgs = payload.specialArgs // {
                        my = my // {
                          pkgs = getUserPkgs {
                            inherit inputs';
                            inherit (merged.value._module.args) pkgs;
                          };
                          node = machineNodes.nodes.${name};
                          inherit (machineNodes) nodes nodesBy;
                        };
                      };
                    }
                  )).merge.v2
                    args;
              in
              merged;
          };
        };
    in
    {
      config = {
        node.type = perMachine options.node.type.default;
      }
      # Containers are machines too, in the nixpkgs that have them.
      // lib.optionalAttrs (options ? container) {
        container.type = perMachine options.container.type.default;
      };
    };

  # nix-darwin can't boot a VM, so like nix-darwin's own tests, this builds a
  # system and runs the test's `test` script against it as `config.out`.
  # Returns null on NixOS.
  runDarwinTest =
    test:
    if os != "darwin" then
      null
    else
      let
        configuration = inputs'.nix-darwin.lib.darwinSystem {
          specialArgs = specialArgs // {
            my = my // {
              pkgs = getUserPkgs {
                inherit inputs';
                inherit (configuration) pkgs;
              };
            };
          };
          modules = [
            darwinTestModule
            { nixpkgs.hostPlatform = system; }
            test
          ];
        };
      in
      configuration.config.system.build.run-test;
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
    inherit my;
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
      # Where the test's machines' files are, for a test that's a directory.
      dir =
        if builtins.readFileType path == "directory" then
          path
        else if baseNameOf path == "default.nix" then
          dirOf path
        else
          null;
      called = lib.callPackageWith (
        pkgs
        // testArgs
        // {
          inherit runDarwinTest;
          runNixOSTest = test: runNixOSTest dir test;
        }
      ) path { };
      isModule =
        !lib.isFunction test
        || args ? config
        || args ? nodes
        || (lib.isAttrs called && !lib.isDerivation called && called ? testScript);
    in
    if isModule then
      runNixOSTest dir {
        imports = [ path ];
        _module.args = testArgs;
      }
    else
      called;

  # Whether a package's tests apply: the package exists and is available here.
  isAvailable =
    name:
    let
      drv = my.pkgs.${name} or null;
    in
    drv != null && (!lib.isDerivation drv || lib.meta.availableOn pkgs.stdenv.hostPlatform drv);
in
lib.listToAttrs (
  lib.concatMap (
    test:
    let
      drv = callTest test.path;
    in
    lib.optional ((test.package == null || isAvailable test.package) && drv != null) (
      lib.nameValuePair test.id drv
    )
  ) tests
)
