# The files in a subdirectory, like `pkgs` or `modules/nixos`, of the flake
# and of every bundle, by name, each with its paths in the flake's private
# directory and in the flake, private first:
#
#   <subdir>/<name>                     (also in private/)
#   bundles/<bundle>/<subdir>/<name>    (also in private/)
#
# The flake and the bundles share one namespace: a name in two of them is an
# error. The flake's private directory isn't another place, but where a file
# can be replaced or added to.
{
  lib,
  lib',
  userFlakePath,
  userBundleNames,
}:
subdir:
let
  # What's in the subdirectory, for the error.
  what =
    {
      pkgs = "Package";
      modules = "Module";
      services = "Service";
    }
    .${lib.head (lib.splitString "/" subdir)};
  places = [ "" ] ++ map (bundleName: "bundles/${bundleName}/") userBundleNames;
  byPlace = map (
    place:
    lib'.genImportPathAttrs [
      "${userFlakePath}/private/${place}${subdir}"
      "${userFlakePath}/${place}${subdir}"
    ]
  ) places;
  pathsByName = lib.zipAttrs byPlace;
  collisions = lib.filterAttrs (_: placesPaths: lib.length placesPaths > 1) pathsByName;
  collision = lib.head (lib.attrNames collisions);
  relative = paths: lib.removePrefix "${userFlakePath}/" (lib.head paths);
in
assert lib.assertMsg (collisions == { })
  "${what} `${collision}` exists in both `${relative (lib.elemAt collisions.${collision} 0)}` and `${
    relative (lib.elemAt collisions.${collision} 1)
  }`";
lib.mapAttrs (_: placesPaths: lib.head placesPaths) pathsByName
