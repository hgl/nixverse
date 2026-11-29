{
  lib',
  userFlake,
  ...
}:
let
  outputs = lib'.load {
    inputs = userFlake.inputs // {
      self = userFlake;
    };
    flakePath = userFlake.outPath;
  };
  inherit (outputs.nixverse) nodes;
in
{
  bundles = {
    expr = {
      inherit (nodes.node0.config)
        rootPkg
        bundlePkg
        publicOnlyPkg
        extraPkg
        folderOnlyPkg
        usesOthersPkg
        rootModuleValue
        bundleModuleValue
        publicOnlyModuleValue
        privateModuleValue
        folderOnlyModuleValue
        folderOsModuleValue
        folderOverrideModuleValue
        hasBundleInput
        bundlesInRootArgs
        ;
    };
    expected = {
      rootPkg = "root-x86_64-linux";
      bundlePkg = "private-x86_64-linux";
      publicOnlyPkg = "public-only-x86_64-linux";
      extraPkg = "extra-x86_64-linux";
      folderOnlyPkg = "folder-only-x86_64-linux";
      usesOthersPkg = "root-x86_64-linux extra-x86_64-linux folder-only-x86_64-linux";
      rootModuleValue = "root-module";
      bundleModuleValue = "private-module";
      publicOnlyModuleValue = "public-only-module";
      privateModuleValue = "private-only-module";
      folderOnlyModuleValue = "folder-only-module";
      folderOsModuleValue = "folder-os-module";
      folderOverrideModuleValue = "folder-nixos-module";
      hasBundleInput = false;
      bundlesInRootArgs = false;
    };
  };
  roles = {
    expr = {
      inherit (nodes.node0.config) serverRoleValue roleNames;
      inherit (nodes.node1.config) clientRoleValue;
    };
    expected = {
      serverRoleValue = "private-server";
      # Not the role only home configurations can import.
      roleNames = [
        "client"
        "server"
        "unused"
      ];
      clientRoleValue = "client";
    };
  };
}
