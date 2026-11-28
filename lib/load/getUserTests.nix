# Finds the tests in `tests` directories next to packages, modules and bundles,
# in the flake and its private directory:
#
#   pkgs/<name>/tests/<test>.nix                 (also in bundles)
#   modules/<type>/<name>/tests/<test>.nix       (also in bundles)
#   bundles/<bundle>/tests/<test>.nix
#
# A test may also be a directory with a default.nix. Each test is identified by
# what it belongs to, like pkgs/<name>/<test>, and records the packages, and the
# modules' entry files, whose use by a node makes it apply to that node.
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
  bundleDirs = bundleName: map (root: "${root}/bundles/${bundleName}") roots;
  # Every place packages and modules can live: the roots and each bundle.
  sources = roots ++ lib.concatMap bundleDirs userBundleNames;

  testsIn =
    dir: lib.mapAttrs (_: paths: lib.head paths) (lib'.allImportPathsInDirs [ "${dir}/tests" ]);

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

  packageTests = lib.concatMap (
    source:
    lib.concatMap (
      name:
      mkTests {
        prefix = "pkgs/${name}";
        dir = "${source}/pkgs/${name}";
        packages = [ name ];
      }
    ) (subdirs "${source}/pkgs")
  ) sources;

  moduleTests = lib.concatMap (
    source:
    lib.concatMap (
      type:
      lib.concatMap (
        name:
        mkTests {
          prefix = "modules/${type}/${name}";
          dir = "${source}/modules/${type}/${name}";
          modules = lib'.optionalPath "${source}/modules/${type}/${name}/default.nix";
        }
      ) (subdirs "${source}/modules/${type}")
    ) moduleTypes
  ) sources;

  bundleTests = lib.concatMap (
    bundleName:
    let
      dirs = bundleDirs bundleName;
      pathsIn = subdir: lib'.allImportPathsInDirs (map (dir: "${dir}/${subdir}") dirs);
    in
    lib.concatMap (
      dir:
      mkTests {
        prefix = "bundles/${bundleName}";
        inherit dir;
        packages = lib.attrNames (pathsIn "pkgs");
        modules = lib.concatMap (
          type: lib.concatLists (lib.attrValues (pathsIn "modules/${type}"))
        ) moduleTypes;
      }
    ) dirs
  ) userBundleNames;

  tests = packageTests ++ moduleTests ++ bundleTests;
  testsById = lib.groupBy (test: test.id) tests;
  duplicates = lib.filterAttrs (_: tests: lib.length tests > 1) testsById;
  duplicate = lib.head (lib.attrValues duplicates);
  relative = path: lib.removePrefix "${userFlakePath}/" path;
in
assert lib.assertMsg (duplicates == { })
  "Test `${(lib.head duplicate).id}` exists in both `${relative (lib.elemAt duplicate 0).path}` and `${relative (lib.elemAt duplicate 1).path}`";
tests
