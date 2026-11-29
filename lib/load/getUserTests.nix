# Finds the tests in `tests` directories next to packages, modules, roles and
# bundles, in the flake and its private directory:
#
#   pkgs/<name>/tests/<test>.nix                 (also in bundles)
#   modules/<type>/<name>/tests/<test>.nix       (also in bundles)
#   bundles/<bundle>/roles/<role>/<type>/tests/<test>.nix
#   bundles/<bundle>/tests/<test>.nix
#
# A test may also be a directory with a default.nix. Each test is identified by
# what it belongs to, like pkgs/<name>/<test>, or bundles/<bundle>/pkgs/<name>/<test>
# in a bundle, and records the packages, and the modules' and roles' entry
# files, whose use by a node makes it apply to that node.
{
  lib,
  lib',
  userFlakePath,
  userBundleNames,
}:
let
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

  mkTests =
    {
      prefix,
      dir,
      packages ? [ ],
      modules ? [ ],
    }:
    lib.mapAttrsToList (testName: path: {
      id = "${prefix}/${testName}";
      inherit path packages modules;
    }) (testsIn dir);

  subdirs =
    dir:
    lib.optionals (lib.pathExists dir) (
      lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir))
    );

  # The tests of the packages and modules in a directory, which is a root or a
  # bundle in it.
  packageTests =
    {
      dir,
      prefix,
      bundle,
    }:
    lib.concatMap (
      name:
      mkTests {
        prefix = "${prefix}pkgs/${name}";
        dir = "${dir}/pkgs/${name}";
        packages = [ { inherit bundle name; } ];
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
          modules = lib'.optionalPath "${dir}/modules/${type}/${name}/default.nix";
        }
      ) (subdirs "${dir}/modules/${type}")
    ) moduleTypes;
  roleTests =
    { dir, prefix, ... }:
    lib.concatMap (
      roleName:
      lib.concatMap (
        type:
        mkTests {
          prefix = "${prefix}roles/${roleName}/${type}";
          dir = "${dir}/roles/${roleName}/${type}";
          modules = lib'.optionalPath "${dir}/roles/${roleName}/${type}/default.nix";
        }
      ) moduleTypes
    ) (subdirs "${dir}/roles");

  rootTests = lib.concatMap (
    dir:
    let
      source = {
        inherit dir;
        prefix = "";
        bundle = null;
      };
    in
    packageTests source ++ moduleTests source
  ) roots;

  bundleTests = lib.concatMap (
    bundleName:
    let
      dirs = map (root: "${root}/bundles/${bundleName}") roots;
      pathsIn = subdir: lib'.genImportPathAttrs (map (dir: "${dir}/${subdir}") dirs);
      # Everything a node can use of the bundle.
      packages = map (name: {
        bundle = bundleName;
        inherit name;
      }) (lib.attrNames (pathsIn "pkgs"));
      modules =
        lib.concatMap (type: lib.concatLists (lib.attrValues (pathsIn "modules/${type}"))) moduleTypes
        ++ lib.concatMap (
          dir:
          lib.concatMap (
            roleName: lib.concatMap (type: lib'.optionalImportPath "${dir}/roles/${roleName}" type) moduleTypes
          ) (subdirs "${dir}/roles")
        ) dirs;
    in
    lib.concatMap (
      dir:
      let
        source = {
          inherit dir;
          prefix = "bundles/${bundleName}/";
          bundle = bundleName;
        };
      in
      packageTests source
      ++ moduleTests source
      ++ roleTests source
      ++ mkTests {
        prefix = "bundles/${bundleName}";
        inherit dir packages modules;
      }
    ) dirs
  ) userBundleNames;

  tests = rootTests ++ bundleTests;
  testsById = lib.groupBy (test: test.id) tests;
  duplicates = lib.filterAttrs (_: tests: lib.length tests > 1) testsById;
  duplicate = lib.head (lib.attrValues duplicates);
  relative = path: lib.removePrefix "${userFlakePath}/" path;
in
assert lib.assertMsg (duplicates == { })
  "Test `${(lib.head duplicate).id}` exists in both `${relative (lib.elemAt duplicate 0).path}` and `${relative (lib.elemAt duplicate 1).path}`";
tests
