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
  nodeTests =
    map
      (node: {
        inherit (node) node;
        tests = map (test: {
          inherit (test) id moduleUsed;
          vmTest = builtins.match ".*-vm-test-run-.*" test.drvPath != null;
        }) node.tests;
      })
      (
        outputs.nixverse.getNodeTests [
          "node0"
          "node1"
        ]
      );
in
{
  nodeTests = {
    expr = nodeTests;
    expected = [
      {
        node = "node0";
        tests = [
          {
            id = "pkgs/tool/basic";
            moduleUsed = false;
            vmTest = false;
          }
          {
            id = "modules/nixos/used/basic";
            moduleUsed = true;
            vmTest = false;
          }
          {
            id = "modules/nixos/used/vm";
            moduleUsed = true;
            vmTest = true;
          }
          {
            id = "bundles/sample/pkgs/bundleTool/basic";
            moduleUsed = false;
            vmTest = false;
          }
          # The node imports one of the bundle's modules.
          {
            id = "bundles/sample/basic";
            moduleUsed = true;
            vmTest = false;
          }
        ];
      }
      {
        node = "node1";
        tests = [
          {
            id = "pkgs/tool/basic";
            moduleUsed = false;
            vmTest = false;
          }
          {
            id = "bundles/sample/pkgs/bundleTool/basic";
            moduleUsed = false;
            vmTest = false;
          }
          # The node holds this role, and not the bundle's other one.
          {
            id = "bundles/sample/roles/held/nixos/basic";
            moduleUsed = true;
            vmTest = false;
          }
          {
            id = "bundles/sample/basic";
            moduleUsed = true;
            vmTest = false;
          }
        ];
      }
    ];
  };
}
