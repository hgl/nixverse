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
  updateHwCommand =
    nodeName:
    (builtins.head (
      outputs.nixverse.getNodeUpdateHwCommands {
        nodeNames = [ nodeName ];
        userFlakeSourcePath = userFlake.outPath;
      }
    )).command;
  installCommand =
    nodeName: args:
    (builtins.head (
      outputs.nixverse.getNodeInstallCommands (
        {
          nodeNames = [ nodeName ];
          userFlakeSourcePath = userFlake.outPath;
          reboot = true;
          lustrate = false;
          generateHardwareConfig = true;
        }
        // args
      )
    )).command;
  deployCommand =
    confirmTimeout:
    (builtins.head (
      outputs.nixverse.getNodeDeployCommands {
        nodeNames = [ "node0" ];
        userFlakeSourcePath = userFlake.outPath;
        nixversePath = "/nixverse";
        dryRun = false;
        ephemeral = false;
        reboot = false;
        inherit confirmTimeout;
      }
    )).command;
  confirmsWithin =
    timeout: command:
    builtins.match ".*\nconfirm_deploy root@node0.example '' ${toString timeout} .*" command != null;
in
{
  deploy-confirm-timeout-from-meta = {
    expr = confirmsWithin 300 (deployCommand null);
    expected = true;
  };
  deploy-confirm-timeout-from-option = {
    expr = confirmsWithin 60 (deployCommand 60);
    expected = true;
  };
  deploy-without-confirm = {
    expr = builtins.match ".*confirm_deploy.*" (deployCommand 0) != null;
    expected = false;
  };
  node0 = {
    expr = {
      inherit (nodes.node0) type name;
      inherit (nodes.node0.meta)
        os
        system
        channel
        foo
        ;
      deploy = {
        inherit (nodes.node0.meta.deploy)
          useSubstitutes
          buildOnRemote
          targetHost
          sshOpts
          ;
      };
      parent = nodes.node0.parent.name;
      groups = builtins.attrNames nodes.node0.groups;
    };
    expected = {
      type = "host";
      name = "node0";
      os = "nixos";
      system = "x86_64-linux";
      channel = "master";
      foo = {
        group0 = 1;
        group0priv = 1;
        node0 = 1;
        node0priv = 1;
      };
      deploy = {
        useSubstitutes = false;
        buildOnRemote = true;
        targetHost = "root@node0.example";
        sshOpts = [
          "Sub0Opt=1"
          "Group0Opt=1"
          "RootOpt=1"
        ];
      };
      parent = "sub0";
      groups = [
        "group0"
        "sub0"
      ];
    };
  };
  group0 = {
    expr = {
      inherit (nodes.group0) type name parent;
      children = builtins.attrNames nodes.group0.children;
      descendants = builtins.attrNames nodes.group0.descendants;
      hosts = builtins.attrNames nodes.group0.hosts;
    };
    expected = {
      type = "group";
      name = "group0";
      parent = null;
      children = [
        "args"
        "groupNode0"
        "sub0"
      ];
      descendants = [
        "args"
        "groupNode0"
        "node0"
        "sub0"
      ];
      hosts = [
        "args"
        "groupNode0"
        "node0"
      ];
    };
  };
  groupNode0 = {
    expr = {
      inherit (nodes.groupNode0) type name;
      inherit (nodes.groupNode0.meta)
        os
        system
        channel
        foo
        ;
      sshOpts = nodes.groupNode0.meta.deploy.sshOpts;
      parent = nodes.groupNode0.parent.name;
    };
    expected = {
      type = "host";
      name = "groupNode0";
      os = "darwin";
      system = "aarch64-darwin";
      channel = "foo";
      foo = {
        groupNode0priv = 1;
      };
      sshOpts = [ "OnlyThis=1" ];
      parent = "group0";
    };
  };
  args = {
    expr = {
      inherit (nodes.args.meta.deploy) targetHost;
      pkg = nodes.args.config.pkg;
      inherit (nodes.args.config) userNodePackages;
    };
    expected = {
      targetHost = "1 baz 1 args nixos x86_64-linux";
      pkg = "x86_64-linux";
      # Configurations get a node's packages, lib and `my`, as outputs do.
      userNodePackages = "true true true";
    };
  };
  update-hw-disk-config = {
    expr =
      builtins.match ".*nixos-generate-config --show-hardware-config --no-filesystems.*" (
        updateHwCommand "args"
      ) != null;
    expected = true;
  };
  install-generate-hw-config = {
    expr =
      builtins.match ".*--generate-hardware-config nixos-generate-config .*" (installCommand "args" { })
      != null;
    expected = true;
  };
  install-no-generate-hw-config = {
    expr =
      builtins.match ".*generate-hardware-config.*" (
        installCommand "args" { generateHardwareConfig = false; }
      ) != null;
    expected = false;
  };
  install-lustrate-generate-hw-config = {
    expr =
      builtins.match ".*nixos-generate-config.*" (installCommand "args" { lustrate = true; }) != null;
    expected = true;
  };
  install-lustrate-no-generate-hw-config = {
    expr =
      builtins.match ".*nixos-generate-config.*" (
        installCommand "args" {
          lustrate = true;
          generateHardwareConfig = false;
        }
      ) != null;
    expected = false;
  };
}
