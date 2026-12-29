{
  lib,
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
  # Each check's derivation name, which some tests are named after what they
  # were given.
  names = drvs: lib.mapAttrs (_: drv: drv.name) drvs;
in
{
  # Every test, unused or not, apart from those that don't apply to the system.
  linux = {
    expr = names outputs.checks.x86_64-linux;
    expected = {
      "pkgs/tool/basic" = "test";
      "pkgs/linuxTool/basic" = "test";
      "modules/nixos/used/basic" = "test";
      "modules/nixos/used/vm" = "vm-test-run-vm";
      "modules/nixos/unused/basic" = "test";
      # The test's instance of site, with its label, on the test's two
      # machines, and the first's file.
      "services/site/basic" = "vm-test-run-site-custom.machine+machine2.machine.blue";
      "bundles/sample/pkgs/bundleTool/basic" = "test";
      # A role of the service on a test machine.
      "bundles/sample/services/pair/vm" = "vm-test-run-pair";
      "bundles/sample/basic" = "test";
      "bundles/other/basic" = "test";
    };
  };
  # No NixOS VM tests, and no tests of packages only available on Linux.
  darwin = {
    expr = names outputs.checks.aarch64-darwin;
    expected = {
      "pkgs/tool/basic" = "test";
      "modules/nixos/used/basic" = "test";
      "modules/nixos/unused/basic" = "test";
      "bundles/sample/pkgs/bundleTool/basic" = "test";
      "bundles/sample/basic" = "test";
      "bundles/other/basic" = "test";
    };
  };
}
