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
  # A bundle's packages, modules and services are with the flake's own, in
  # pkgs', modules' and services'.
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
    };
  };
  # The hosts importing a module, from their module graphs, and the hosts
  # playing a role.
  nodes = {
    expr = builtins.fromJSON nodes.node1.config.environment.etc.nodes.text;
    expected = {
      hosts = [
        "node0"
        "node1"
      ];
      groups = [ ];
      current = "node1";
      rootModule = [ "node0" ];
      privateModule = [ "node0" ];
      pairServer = [ "node0" ];
      node0Modules = [
        "bundleModule"
        "folderOnlyModule"
        "folderOsModule"
        "folderOverrideModule"
        "privateModule"
        "publicOnlyModule"
        "rootModule"
      ];
      node0Services = {
        pair.roles.server = true;
      };
      node1Services = {
        pair.roles.client = true;
      };
    };
  };
  services = {
    expr = {
      server = nodes.node0.config.environment.etc.pair-server.text;
      client = nodes.node1.config.environment.etc.pair-client.text;
    };
    expected = {
      # The private service, which builds on the public one.
      server = "private server, clients: node1";
      client = "client of node0";
    };
  };
}
