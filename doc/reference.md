# Nixverse Reference

The reference is currently outdated. Please wait for a new version.

The Quick Start section in README is update-to-date.

Table of Contents

1. [Installation](#installation)
   1. [From Scratch](#from-scratch)
   1. [Migrating from an Existing `flake.nix`](#migrating-from-an-existing-flakenix)
   1. [Entrypoint](#entrypoint)
1. [Defining Nodes](#defining-nodes)
   1. [Node Meta Configuration](#node-meta-configuration)
   1. [The `my` Argument](#the-my-argument)
   1. [`my.nodes`](#mynodes)
   1. [Special Node Meta Configuration Values](#special-node-meta-configuration-values)
   1. [`channel` and `my.inputs'`](#channel-and-myinputs)
   1. [Flake Inputs Naming Rules](#flake-inputs-naming-rules)
   1. [The `pkgs-unstable` Argument](#the-pkgs-unstable-argument)
   1. [The `lib` Argument and `my.lib`](#the-lib-argument-and-mylib)
   1. [Auto-imported Node Files](#auto-imported-node-files)
1. [Defining Groups](#defining-groups)
   1. [Group Meta Configuration](#group-meta-configuration)
   1. [Special Group Meta Configuration Values](#special-group-meta-configuration-values)
1. [Defining Custom Lib Functions](#defining-custom-lib-functions)
1. [Defining Custom Packages](#defining-custom-packages)
1. [Defining Custom Modules](#defining-custom-modules)
1. [Defining Tests](#defining-tests)
1. [Defining Home Manager Configurations](#defining-home-manager-configurations)
1. [Secrets Management](#secrets-management)
   1. [Sops Secrets and Cascading](#sops-secrets-and-cascading)
   1. [Sharing a Secret between Nodes](#sharing-a-secret-between-nodes)
   1. [Encrypting and Decrypting Files](#encrypting-and-decrypting-files)
   1. [Host Keys](#host-keys)
   1. [Generating Files with Artifacts](#generating-files-with-artifacts)
1. [Private Configurations and Secrets](#private-configurations-and-secrets)
1. [The `nixverse` Command Line Tool](#the-nixverse-command-line-tool)
   1. [Install the `nixverse` Command Line Tool](#install-the-nixverse-command-line-tool)
   1. [Deploy Multiple Nodes in Parallel](#deploy-multiple-nodes-in-parallel)
   1. [Install NixOS and nix-darwin](#install-nixos-and-nix-darwin)

## Installation

### From Scratch

To create a new Nixverse project from scratch, execute the following commands, replacing `<flakeDir>` with your desired path:

```bash
$ mkdir -p <flakeDir>
$ cd <flakeDir>
$ nix flake init -t github:hgl/nixverse
```

### Migrating from an Existing `flake.nix`

To integrate Nixverse into an existing `flake.nix`, update it as follows:

```nix
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Add your other flake inputs here
    nixverse = {
      url = "github:hgl/nixverse";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };
  outputs = { self, nixverse, ... }: nixverse.load self {
    # Include your custom flake outputs here
  };
}
```

Ensure other flake inputs are renamed appropriately to follow Nixverse's naming conventions (see [Flake Inputs Naming Rules](#flake-inputs-naming-rules)). Refer to [Defining Nodes](#defining-nodes) for details on how inputs are utilized by nodes.

### Entrypoint

The `nixverse.load` function serves as the entrypoint for Nixverse. It requires two arguments:

1. `self`: The reference to your flake's final outputs, passed from the outputs attribute.
2. **Custom Flake Outputs**: An attribute set containing your custom flake outputs.

## Defining Nodes

A node corresponds to an entry in the flake outputs `nixosConfigurations` or `darwinConfigurations`.

Two files are required to define a node:

- `node.nix`: contains the node's meta configuration.
- `configuration.nix`: contains the standard NixOS or nix-darwin configuration.

```nix
# nodes/hgl/node.nix
{
  os = "nixos";
  channel = "unstable";
}
```

```nix
# nodes/hgl/configuration.nix
{
  users.mutableUsers = false;
  services.openssh.enable = true;
}
```

This defines `nixosConfigurations.hgl` in the flake outputs.

From here on, configuration in `node.nix` (or `group.nix`, see [Defining Groups](#defining-groups)) are called "meta configuration", while those in `configuration.nix` (and its imports) are simply "configurations".

For more on configuration options, consult the [NixOS configuration options](https://nixos.org/manual/nixos/unstable/options), or [nix-darwin configuration options](https://daiderd.com/nix-darwin/manual/index.html).

## Node Meta Configuration

A node's meta configuration is an attribute set or a function that returns an attribute set.

### The `my` Argument

Everything Nixverse provides from your flake comes in one argument, `my`, in every file Nixverse loads. What it has depends on the file:

| Attribute         | Description                                                                                      | Available to                                                                              |
| ----------------- | ------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------- |
| `my.lib`          | The [custom lib](#defining-custom-lib-functions).                                                | Everything                                                                                |
| `my.inputs'`      | The flake inputs, adapted (see [`channel` and `my.inputs'`](#channel-and-myinputs)).             | Meta configurations, configurations, home manager configurations, packages, per-system outputs, tests |
| `my.inputs`       | The flake inputs, as they are in `flake.nix`.                                                    | Lib files, services, `secrets.nix`, flake outputs                                         |
| `my.node`         | The current host (with `my.node.meta`, `my.node.config`).                                        | Meta configurations, configurations, home manager configurations, VM test machines        |
| `my.nodes`        | Every host and group, by name (`my.nodes.<name>`).                                               | Meta configurations, configurations, home manager configurations, `secrets.nix`, outputs, VM test machines |
| `my.nodesBy`      | Dynamic node indexes: `hosts`, `groups`, `services.<name>.roles.<role>`, `modules.<name>`.       | Meta configurations, configurations, home manager configurations, `secrets.nix`, outputs, VM test machines |
| `my.pkgs`         | The [custom packages](#defining-custom-packages).                                                | Configurations, home manager configurations, packages, per-system outputs, tests          |
| `my.modules`      | The [custom modules](#defining-custom-modules).                                                  | Configurations, home manager configurations, tests                                        |
| `my.services`     | The [services](#defining-services).                                                              | Configurations, tests                                                                     |
| `my.artifacts`    | The artifacts and their groups, by name (`my.artifacts.<name>`).                                 | Configurations, artifacts                                                                 |
| `my.service`      | The current service (`name`, `config`, `nodes`), inside a role module.                           | Service role modules                                                                      |
| `my.privatePath`  | The path of the [private directory](#private-configurations-and-secrets), if there is one.       | Configurations, tests                                                                     |
| `my.outputs'`     | The flake's outputs, with those of the system.                                                   | Per-system outputs                                                                        |
| `my.outputs`      | The flake's outputs.                                                                             | Flake outputs                                                                             |
| `my.secrets`      | The secrets (see [Sharing a Secret between Nodes](#sharing-a-secret-between-nodes)).             | `secrets.nix`                                                                             |

The prime tells the adapted from the plain. `my.inputs'` is filtered and renamed for the node, with the packages of its system, in meta configurations, configurations, home manager configurations, packages and tests, and has the flake's inputs with the packages of the system in per-system outputs. `my.inputs` has them as they are in `flake.nix`. Likewise, `my.outputs'` has the outputs of the system where `my.outputs` has them all.

In a configuration, `my.pkgs` is built with the configuration's own nixpkgs, so its `imports` must not depend on `my.pkgs`, or evaluation fails with infinite recursion.

### `my.nodes`, `my.node` and `my.nodesBy`

A host's meta configuration lives at `node.meta` and can be accessed in both `meta.nix` and its configuration files from `my.node` and `my.nodes`:

```nix
# nodes/hgl/meta.nix
{ lib, ... }: {
  system = lib.mkDefault "x86_64-linux";
  channel = lib.mkDefault "unstable";
  deploy.sshOpts = [ "ServerAliveInterval=30" ];
}
```

`my.node`, `my.nodes`, and `my.nodesBy` provide:

| Attribute                                       | Description                                                                   |
| ----------------------------------------------- | ----------------------------------------------------------------------------- |
| `my.node`                                       | The current host (with `meta`, `config`, `parent`, `groups`). |
| `my.nodes.<name>`                               | Every host and group, by name, like `my.nodes.hgl` or `my.nodes.routers`.     |
| `my.nodesBy.hosts.<name>`                       | Every host, by name.                                                          |
| `my.nodesBy.groups.<name>`                      | Every [group](#defining-groups), by name.                                     |
| `my.nodesBy.services.<name>.roles.<role>`       | The hosts playing a role of a [service](#defining-services), by name.         |
| `my.nodesBy.modules.<name>`                     | The hosts importing a [custom module](#defining-custom-modules), by name.     |
| `my.nodesBy.artifacts.<name>.<output>`          | The hosts using an artifact's secret output, by name.                         |

Which hosts play a role or import a module comes from their configurations' module graphs: what they import, however they import it. A configuration's `imports` must not depend on `my.nodesBy.services`, `my.nodesBy.modules`, or `my.service.nodes`, or evaluation fails with infinite recursion. Which hosts use an artifact's secret output comes from their `sops.secrets`, which must not depend on `my.nodesBy.artifacts`.

Typically, define authoritative values in `configuration.nix`. Other nodes can access these via `my.nodes.<name>.config` (see below for explanation on `config`.) Only put a value in the meta configuration when it presents the configurable data in a much cleaner way.

### Special Node Meta Configuration Values

There are a few special meta configuration values:

Required:

- `os`
  - Define the node under `nixosConfigurations` or `darwinConfigurations`.
  - Type: one of `"nixos"`, `"darwin"`,
- `channel`
  - Use the flake inputs with the corresponding channel value.
  - Type: string

Read Only:

- `name`
  - The node's name.
  - **Type**: string
- `type`
  - **Type**: `"node"`
- `config`
  - The node's resolved NixOS or nix-darwin configuration value.
  - **Type**: attribute set
- `parents`
  - The node's parent groups.
  - **Type**: attribute set of groups
- `groups`
  - The node's ancestor groups.
  - **Type**: attribute set of groups

Optional

- `deploy.targetHost`
  - Deploy this node to the specified host when running `nixverse node deploy`. Leave empty to deploy locally.
  - **Type**: string
  - **Example**: `root@nixos`
- `deploy.buildOnRemote`
  - Build the configuration on the host at `deploy.targetHost`.
  - **Type**: boolean
  - **Default**: `false`
- `deploy.useRemoteSudo`
  - Prefix remote commands that run on `deploy.targetHost` with `sudo`, allowing deploying as non-root user.
  - **Type**: boolean
  - **Default**: `false`
- `deploy.sshOpts`
  - Set ssh options for connection to `deploy.targetHost`.
  - **Type**: list of strings
  - **Default**: `[]`
  - **Example**: `[ "StrictHostKeyChecking=no" ]`
- `deploy.confirmTimeout`
  - How many seconds a remote NixOS node waits after activating its new system to be reached again before switching back to its previous one (see [Deploy Multiple Nodes in Parallel](#deploy-multiple-nodes-in-parallel)). Raise it for a node whose address can change when it activates, such as a router, so DNS has time to update. `0` turns this off.
  - **Type**: unsigned integer
  - **Default**: `120`
- `users.<profile>.name`
  - The user name the Home Manager profile `<profile>` (i.e., `users/<profile>/` directories) is applied to on this node. See [Defining Home Manager Configurations](#defining-home-manager-configurations).
  - **Type**: string
  - **Default**: `<profile>`
- `users.<profile>.enable`
  - Whether to apply the Home Manager profile `<profile>` on this node.
  - **Type**: boolean
  - **Default**: `true`
- `install.targetHost`
  - Install NixOS to this node when running `nixverse node install`.
  - **Type**: string
  - **Default**: `config.deploy.targetHost`
- `install.buildOnRemote`
  - Build the configuration on the host at `install.targetHost`.
  - **Type**: boolean
  - **Default**: `config.deploy.buildOnRemote`
- `install.sshOpts`
  - Set ssh options for connection to `install.targetHost`.
  - **Type**: list of strings
  - **Default**: `config.deploy.sshOpts`
  - **Example**: `[ "StrictHostKeyChecking=no" ]`

### `channel` and `my.inputs'`

The `channel` meta configuration determines which flake inputs are available to a node, as `my.inputs'`:

```nix
# flake.nix
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgs-stable-nixos.url = "github:NixOS/nixpkgs/nixos-24.05";
    nixpkgs-stable-darwin.url = "github:NixOS/nixpkgs/nixpkgs-24.05-darwin";
    nixvim-unstable = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nixvim-stable-nixos = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs-stable-nixos";
    };
    nixvim-stable-darwin = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs-stable-darwin";
    };
  }
}
```

```nix
# nodes/linux-server/node.nix
{ my }: {
  os = "nixos";
  channel = "stable";
  vlanIds = my.inputs'.nixpkgs-unstable.lib.range 2 10
}
# nodes/linux-server/configuration.nix
{ my, ... }: {
  # uses nixvim-stable-nixos
  imports = [ my.inputs'.nixvim.modules.nixvim ]
}
```

```nix
# nodes/linux-desktop/node.nix
{
  os = "nixos";
  channel = "unstable";
}
# nodes/linux-desktop/configuration.nix
{ my, ... }: {
  # uses nixvim-unstable
  imports = [ my.inputs'.nixvim.modules.nixvim ]
}
```

```nix
# nodes/mac/node.nix
{
  os = "darwin";
  channel = "stable";
}
# nodes/mac/configuration.nix
{ my, ... }: {
  # uses nixvim-stable-darwin
  imports = [ my.inputs'.nixvim.modules.nixvim ]
}
```

### Flake Inputs Naming Rules

Flake inputs are filtered and renamed for each node. The following rules apply:

1. An input's name is of the pattern `<project>[-<channel>][-<os>]`.
1. `<os>` must be dropped when `<channel>` is `any`, and is other optional. When it exists, it's either `nixos` or `darwin`.
1. `<channel>` can be any value.
1. An input is only available to a node, as `my.inputs'.<project>`, if (both must be satisfied)
   1. its `<channel>` is `any` or is the same as the node's meta configuration `channel`
   1. its `<os>` is omitted or is the same as the node's meta configuration `os`.
1. If an input `<project>-unstable` exists, and a node's meta configuration `channel` is not `"unstable"`, it's avaliable to the node as `my.inputs'.<project>-unstable`. This allows a stable node to also use unstable packages for example.
1. If both `<channel>` are `<os>` omitted (make sure `<project>` doesn't accidentally apply the previous rules), the input is not available to any nodes, and is only usable in `flake.nix`. This should generally be avoided and is only useful for the `nixverse` input.

Examples:

| Flake Input            | node's `os` | node's `channel` | name in `my.inputs'` |
| ---------------------- | ----------- | ---------------- | -------------------- |
| nixvim-unstable        | `"darwin"`  | `"unstable"`     | nixvim           |
| nixvim-unstable        | `"nixos"`   | `"foo"`          | nixvim-unstable  |
| nixvim-unstable-darwin | `"nixos"`   | `"unstable"`     | _not available_  |
| nixvim-unstable-nixos  | `"nixos"`   | `"unstable"`     | nixvim           |
| nixvim-foo-nixos       | `"nixos"`   | `"foo"`          | nixvim           |
| nixvim-foo             | `"darwin"`  | `"foo"`          | nixvim           |
| nixvim-any             | `"nixos"`   | `"foo"`          | nixvim           |
| nixvim                 | `"darwin"`  | `"foo"`          | _not available_  |

### The `pkgs-unstable` Argument

As a shortcut, if an input named `nixpkgs-unstable` or `nixpkgs-unstable-<os>` exists, and a node's `channel` is not `"unstable"`, it's configuration files are provided with a `pkgs-unstable` argument, which contains packages from nixpkgs' unstable channel.

### The `lib` Argument and `my.lib`

`node.nix` also has access to a `lib` argument, which the same as the one in its configuration files: the `lib` attribute from the corresponding `nixpkgs` input.

In addition, it also has access to `my.lib`, which is explained in [Defining Custom lib Functions](#defining-custom-lib-functions).

### Auto-imported Node Files

A few files inside the node folder (e.g., `nodes/hgl`) will be imported automatically:

- `hardware-configuration.nix`: generated automatically when running `nixverse node install` (unless `--no-generate-hardware-config` is passed), and can be updated later with `nixverse node update-hw`, or generated manually with `nixos-generate-config`.
- `disk-config.nix`: refer to the section on [installing NixOS and nix-darwin](#install-nixos-and-nix-darwin).

## Defining Groups

A group does not directly define an entry in the flake output `nixosConfigurations` or `darwinConfigurations`, but can define multiple nodes at once or contain other groups using a `group.nix` file and associated `configuration.nix` files.

```nix
# nodes/web-servers/group.nix
{
  common = {
    os = "nixos";
    channel = "stable";
    domain = "example.com"
  };
  web-server1 = { my }: {
    fqdn = "${my.nodes.current.name}.${my.nodes.current.domain}"
  };
  web-server2 = { my }: {
    fqdn = "${my.nodes.current.name}.${my.nodes.current.domain}"
  };
}
```

```nix
# nodes/web-servers/web-server1/configuration.nix
{
  users.mutableUsers = false;
  services.openssh.enable = true;
}
```

```nix
# nodes/web-servers/web-server2/configuration.nix
{
  users.mutableUsers = false;
  services.openssh.enable = true;
}
```

Two flake outputs `nixosConfigurations.web-server1` and `nixosConfigurations.web-server1` are then automatically defined.

## Group Meta Configuration

A `group.nix` file must contain an attribute set where

- Each key is a node or group name.
- Each values is an attribute set or a function returning an attribute set.
- The `common` key defines shared, overridable meta configurations for these nodes or groups.

The `common` meta configuration accepts two arguments:

- `common`: the `common` meta configuration itself.
- `my`: see [The `my` Argument](#the-my-argument), with meta configurations from all nodes/groups in `my.nodes`.

All other meta configurations accepts the `my` argument.

With these arguments, the previous example can actually be simplified:

```nix
# nodes/web-servers/group.nix
{
  common = { common, my }: {
    os = "nixos";
    channel = "stable";
    domain = "example.com";
    fqdn = "${my.nodes.current.name}.${common.domain}";
  };
  web-server1 = {};
  web-server2 = {};
}
```

For each key that is not `"common"`, if a node or group is already defined by a `node.nix` or `group.nix` file, it means that this group contains the node or group. Otherwise, it defines a new node. Such a node can be defined by multiple parent groups. Its final meta configuration comes from deeply merging each parent's corresponding meta configuration, in parent names' lexical order (e.g., node meta configuration of `parentB` overrides that of `parentA`).

```nix
# nodes/servers-a/group.nix
{
  server = {
    x = "a"
  };
}
```

```nix
# nodes/servers-b/group.nix
{
  server = {
    x = "b"
  };
}
```

```nix
# nodes/servers-a/server/configuration.nix
{ my, ... }: {
  # my.nodes.current.x equals to "b"
}
```

A node can be contained by multiple layers of groups (ancestors), and its final meta configuration is a result of merging the meta configurations from all ancestor groups deeply, in the following order:

```
grandparent < parentB < parentA < node itself
```

Where `<` means "whose corresponding meta configuration gets overridden by".

```nix
# nodes/servers/group.nix
{
  web-servers = {
    x = "grandparent"
  };
}
```

```nix
# nodes/web-servers/group.nix
{
  web-server1 = {
    x = "parent"
  };
}
```

```nix
# nodes/web-server1/node.nix
{
  x = "self";
}
```

```nix
# nodes/web-server1/configuration.nix
{ my, ... }: {
  # my.nodes.current.x equals to "self"
}
```

### Special Group Meta Configuration Values

Read Only:

- `name`
  - The group's name.
  - **Type**: string
- `type`
  - **Type**: `"group"`
- `children`
  - The group's child node or groups.
  - **Type**: attribute set of nodes or groups
- `descendants`
  - The group's descendant nodes and groups.
  - **Type**: attribute set of nodes or groups
- `hosts`
  - The group's descendant nodes, without groups.
  - **Type**: attribute set of nodes
- `parents`
  - The group's parent groups.
  - **Type**: attribute set of groups
- `groups`
  - The group's ancestor groups.
  - **Type**: attribute set of groups

### Auto-imported Group Files

The `configuration.nix` file and all [auto-imported node files](#auto-imported-node-files) can also be created for a group, and will be imported by the corresponding node(s). Specifically:

- Files in `nodes/<group>/common` are imported by all descendant nodes.
- Files in `nodes/<group>/<node>` are imported by the child node.
- Files in `nodes/<group>/<subgroup>` are imported by all descendant nodes of the subgroup.

The previous example configuration for web servers can be simplified as:

```nix
# nodes/web-servers/common/configuration.nix
{
  users.mutableUsers = false;
  services.openssh.enable = true;
}
```

## Defining Custom Lib Functions

The custom lib, available as `my.lib`, is defined at `lib/default.nix` or `lib.nix`.

If the file evaluates to a function, the following arguments are available:

- `lib`: lib from the `nixpkgs-unstable`' flake input.
- `my.lib`: the custom lib itself.
- `my.inputs`: your flake inputs. Notice unlike the `my.inputs'` offered to modules, the flake inputs are not renamed.

Examples:

```nix
# lib.nix
{
  plusOne = a: a + 1;
}
```

```nix
# nodes/hgl/configuration.nix
{ my, ... }: {
  # my.lib.plusOne 1 equals 2 here
}
```

## Defining Custom Packages

Custom packages, available to configuration files as `my.pkgs`, are defined in the `pkgs/<name>.nix` or `pkgs/<name>/default.nix` file. Each file should be a function that returns a nix derivation.

Packages that belong together with modules can live in a [bundle](#defining-bundles) instead.

You can specify the dependent package names as the function's arguments, plus:

- `pkgs-unstable`: exists only if the node accessing `my.pkgs` uses a channel not equal to `"unstable"` and a `nixpkgs-unstable` input exists. It provides unstable nixpkgs packages.
- `my`: with the custom packages in `my.pkgs`, and `my.lib` and `my.inputs'`.
- [Nixverse's packages](../pkgs)

```nix
# pkgs/greet.nix
{
  writeShellScriptBin,
}:
writeShellScriptBin "greet" ''
  echo hi
''
```

```nix
# nodes/hgl/configuration.nix
{ my, ... }: {
  environment.systemPackages = [ my.pkgs.greet ];
  # "greet" command will be available in your $PATH
}
```

In your flake.nix, these packages can be accessed by calling the `nixverse.loadPkgs'` function. It requires two arguments:

1. `self`: The reference to your flake's final outputs, passed from the outputs attribute.
2. An attribute set containing:
3. `nixpkgs`: the `nixpkgs` input
4. `system`:

For example:

```nix
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Add your other flake inputs here
    nixverse = {
      url = "github:hgl/nixverse";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };
  outputs = { self, nixpkgs-unstable, nixverse, ... }: nixverse.load self {
    packages = nixverse.lib.forAllSystems (system: {
      inherit (nixverse.loadPkgs' self {
        nixpkgs = nixpkgs-unstable;
        inherit system;
      }) foo bar;
    })
  };
}
```

This exposes the foo and bar packages through the `packages` output, with their dependencies tracking the `nixpkgs-unstable` input.

## Defining Custom Modules

Custom modules, available to configuration files as `my.modules`, are defined in the `modules/<type>/<name>.nix` or `modules/<type>/<name>/default.nix` file, where `<type>` is one of `"os"`, `"nixos"`, `"darwin"`. Modules under `modules/os` are made available to both NixOS and Darwin nodes. Modules under `modules/nixos` or `modules/darwin` are made available to a node if the node's `os` meta configuration equals their `<type>`, and override a `modules/os` module with the same name.

Custom home manager modules, available to home configuration files (explained later) as `my.modules`, are defined in the `modules/home/<name>.nix` or `modules/home/<name>/default.nix` file.

Modules that belong together with packages, or that set up several nodes to work together, can live in a [bundle](#defining-bundles) instead.

```nix
# modules/nixos/my-nixvim.nix
{
  programs.nixvim = {
    enable = true;

    colorschemes.catppuccin.enable = true;
    plugins.lualine.enable = true;
  };
}
```

```nix
# nodes/hgl/configuration.nix
{ my, ... }: {
  imports = [ my.modules.my-nixvim ];
}
```

## Defining Bundles

A bundle keeps everything that makes up one thing in one directory, `bundles/<bundle>`: its packages, its modules, and its services. They're with the flake's own:

| In `bundles/<bundle>`     | Available as            |
| ------------------------- | ----------------------- |
| `pkgs/<name>`             | `my.pkgs.<name>`          |
| `modules/<type>/<name>`   | `my.modules.<name>`       |
| `services/<name>`         | `my.services.<name>`      |

Each is a `.nix` file or a directory with a `default.nix`, and packages, modules and services work like [custom packages](#defining-custom-packages), [custom modules](#defining-custom-modules) and [services](#defining-services), including what `<type>` can be. The flake and its bundles share one namespace: a name in two of them, like `pkgs/foo` and `bundles/<bundle>/pkgs/foo`, is an error. The `private` directory isn't another place: `private/bundles/<bundle>/pkgs/foo` replaces `bundles/<bundle>/pkgs/foo`, as for the flake's own.

## Defining Services

A service is something that runs on one or more nodes, each playing one of its roles, such as a website with a web server and a database. It's defined in `services/<name>.nix` or `services/<name>/default.nix`, or in a [bundle](#defining-bundles), and nodes get it from `my.services`, its configuration, roles included, in `my.services.<name>.config`. A private service replaces the public one with the same name, and can import it to build on it.

```nix
# nodes/server0/configuration.nix
{ my, ... }: {
  imports = [
    my.services.blog.config.roles.app
    my.services.blog.config.roles.db
  ];
}
```

Only the nodes' imports say what runs where. Moving the database to another node means moving its import there.

A service is a module of its own kind, evaluated once per service. It declares its settings as options, sets them, and lists its roles in `roles`:

```nix
# services/wordpress/default.nix
{ config, lib, ... }: {
  options = {
    domains = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "wordpress-${config.name}";
    };
  };
  config.roles = {
    app = ./app.nix;
    db = ./db.nix;
  };
}
```

A service can import other services to build on them. Defining a role they have adds to it, and a role they don't have adds a new one:

```nix
# services/blog/default.nix
{
  imports = [ ../wordpress ];
  domains = [ "blog.example.com" ];
}
```

A service is only evaluated when a node imports one of its roles, so a service that leaves a setting without a default, like `wordpress` above, can be built on but not used directly: importing its roles fails with the module system's error for the missing setting.

The options of a service are its own and don't exist in NixOS. Besides its settings, a service only has `roles.<role>`, a module for the nodes playing that role, usually a file, and `name`.

Like a submodule in `attrsOf`, such as `users.users.<name>`, a service gets its key in `my.services`, its file's name, as the `name` argument, and its `name` option defaults to it. The key is the service's identity: it's how nodes import it and how `my.nodes.services` refers to it. The option is for naming what the service creates, and a service can set it, for example to keep the names of what already exists:

```nix
# services/wordpress-blog/default.nix
{
  imports = [ ../wordpress ];
  name = "blog";
  domains = [ "blog.example.com" ];
}
```

Like a NixOS system from `nixosSystem`, `my.services.<name>` is the service's evaluation: its configuration in `config`, its `options`, and `extendModules`, which evaluates it again with more modules and gives a new evaluation, leaving the original as it is. Its roles get the settings of the evaluation they come from:

```nix
(my.services.blog.extendModules {
  modules = [ { domains = lib.mkForce [ "blog.test" ]; } ];
}).config.roles.app
```

### Roles

A role is a module for a node, with the service in `my.service` alongside the host's usual `my` attributes:

| Attribute                | Description                                                       |
| ------------------------ | ----------------------------------------------------------------- |
| `my.service.name`        | The service's key in `my.services`, as in `my.nodesBy.services.<name>`. |
| `my.service.config`      | Its configuration: its settings, such as `my.service.config.domains`, and its roles' modules in `roles`. It's also what nodes get as `my.services.<name>.config`. |
| `my.service.nodes`       | The hosts playing each of the service's roles, by role name (shorthand for `my.nodesBy.services.<name>.roles`). |

The nodes playing each role are in `my.service.nodes.<role>` (or `my.nodesBy.services.<name>.roles.<role>`):

```nix
# services/wordpress/app.nix
{ my, ... }:
let
  dbIsLocal = my.service.nodes.db ? ${my.node.name};
in
{
  services.phpfpm.pools."wordpress-${my.service.config.name}".user = my.service.config.user;
  # ...
}
```

Two services built on the same service can run on the same node, since each role is imported for its own service. Name what a role creates after `my.service.config.name` so that they don't collide.

Each role is imported under a key of its own, `nixverse:service:<name>:<role>`, which is how `my.nodesBy.services` finds the nodes playing it, so a role's `imports` must not depend on `my.nodesBy.services` or `my.service.nodes`. Only the role file itself gets `my.service`, not the files it imports.

## Defining Tests

Tests live in a `tests` directory next to the package, module, service or bundle they test, in your flake or its `private` directory:

| What's tested      | Where its tests go                                                      |
| ------------------ | ----------------------------------------------------------------------- |
| a package          | `pkgs/<name>/tests/<test>.nix`                                          |
| a module           | `modules/<type>/<name>/tests/<test>.nix`                                |
| a service          | `services/<name>/tests/<test>.nix`                                      |
| a bundle           | `bundles/<bundle>/tests/<test>.nix`                                     |

Packages, modules and services in bundles keep their tests next to them too, like `bundles/<bundle>/modules/<type>/<name>/tests/<test>.nix`. A test can also be a directory with a `default.nix`, for example to keep fixtures next to it. Packages, modules and services need the directory form (`<name>/default.nix`) to have tests.

Every test is a check in your flake's `checks` output, named by what it belongs to and its name, like `pkgs/<name>/<test>`, `services/<name>/<test>` or `bundles/<bundle>/modules/<type>/<name>/<test>`, next to the checks you define in `outputs`. So `nix flake check` runs all of them, whether a node uses what they test or not, and `nix build '.#checks.<system>."<id>"'` runs one.

Each test is built for each of the flake's systems with nixpkgs unstable, and gets no node: it tests what it belongs to on its own. A test is left out of a system it doesn't apply to: a NixOS VM test or a nix-darwin test on the other OS, and a package's test where the package isn't available, as its `meta.platforms` says. `nix flake check` only builds the current system's checks unless given `--all-systems`. Building a test for another system, like NixOS VM tests from a Mac, needs a [remote builder](https://nix.dev/manual/nix/latest/advanced-topics/distributed-builds) for that system with the `nixos-test` feature.

A test is one of two kinds, the same as in nixpkgs:

- A NixOS VM test is a NixOS test module, like those in nixpkgs' `nixos/tests`, which Nixverse runs with nixpkgs' [`runNixOSTest`](https://nixos.org/manual/nixpkgs/unstable/#tester-runNixOSTest). It's left out of nix-darwin systems.
- Any other test is a function called like a package, returning a derivation that builds only if the test passes.

Both get these arguments besides nixpkgs' own:

- `my`, with `my.pkgs`, `my.lib`, `my.inputs'`, `my.modules`, `my.services` and `my.privatePath`: as in a node's configuration on the system

The machines of a NixOS VM test get the same `my` too, like a node's configuration, with `my.pkgs` built with the machine's nixpkgs, and `my.node`, `my.nodes` and `my.nodesBy` like a host's, with the test's machines as the hosts: `my.nodes.<machine>` has the machine's `name`, `config`, `modules` and `services`, `my.node` is the machine itself, and `my.nodesBy.services` and `my.nodesBy.modules` tell what the machines import, from their module graphs. So a role finds the machines playing the service's other roles as it would find nodes. If the test is a directory, a machine's files are in its `nodes/<machine>` directory, available as `path` and `privatePath`, like a node's. The test's own `nodes`, like `nodes.server = { ... }`, still defines its machines.

A test called like a package also gets:

- `runNixOSTest`: runs a NixOS test module, for a test that needs to build one itself. It returns `null`, leaving the test out, on nix-darwin systems.
- `runDarwinTest`: nix-darwin can't boot a VM, so like nix-darwin's own tests, this builds a nix-darwin system from a module and runs the module's `test` shell script against the built system, available as `config.out`. It returns `null`, leaving the test out, on NixOS systems.

A service's tests test an instance of it with their own settings, made with `extendModules` (see [Defining Services](#defining-services)), and import its roles into their machines:

```nix
# services/wordpress/tests/serves.nix
{ my, ... }:
let
  site = my.services.wordpress.extendModules {
    modules = [ { domains = [ "example.test" ]; } ];
  };
in
{
  name = "wordpress-serves";
  nodes.server.imports = with site.config.roles; [ proxy app db ];
  testScript = ''
    server.wait_for_unit("nginx.service")
  '';
}
```

Nixverse treats a test as a NixOS test module when it's an attribute set, takes the test framework's `config` or `nodes` arguments, or returns a `testScript` instead of a derivation.

Tests should be pure: put their data next to them, or build it in the test.

```nix
# modules/nixos/greeter/tests/starts.nix
{ my, ... }:
{
  name = "greeter-starts";
  nodes.machine = {
    imports = [ my.modules.greeter ];
    services.greeter.enable = true;
  };
  testScript = ''
    machine.wait_for_unit("greeter.service")
  '';
}
```

```nix
# pkgs/greet/tests/runs.nix
{ runCommand, my, ... }:
runCommand "greet-runs" { } ''
  ${my.pkgs.greet}/bin/greet | grep hi
  touch $out
''
```

```nix
# modules/darwin/greeter/tests/agent.nix
{ runDarwinTest, my, ... }:
runDarwinTest (
  { config, ... }:
  {
    imports = [ my.modules.greeter ];
    services.greeter.enable = true;
    test = ''
      grep greeter ${config.out}/activate
    '';
  }
)
```

## Defining Home Manager Configurations

A home manager configuration can be defined by these files:

- `nodes/<node>/users/<profile>/home.nix`: contains the home manager configuration for `<profile>`, available to `<node>`.
- `nodes/<group>/common/users/<profile>/home.nix`: contains the home manager configuration for `<profile>`, available to all `<group>`'s descendant nodes.
- `nodes/<group>/<node>/users/<profile>/home.nix`: contains the home manager configuration for `<profile>`, available to `<node>`.

The above files can co-exist, and they are all auto-imported. Nixverse will also import the home manager module and configurate it appropriately. When one of these files exists, make sure the a `home-manager` flake input (after renaming) exist.

By default, a profile is applied to the user of the same name. To share a profile among nodes that use different user names, set `users.<profile>.name` in the node's meta configuration:

```nix
# nodes/pcs/meta.nix
{ lib, ... }:
{
  users.main.name = lib.mkDefault "alice";
}

# nodes/pcs/nodes/work-laptop/meta.nix
{
  users.main.name = "alice.smith";
}
```

`nodes/pcs/users/main/home.nix` is now applied to `alice` on `laptop` and to `alice.smith` on `work-laptop`. Use `my.node.meta.users.main.name` in system configurations to refer to the user name, e.g., `users.users.${my.node.meta.users.main.name}.shell = pkgs.fish;`. Set `users.<profile>.enable = false` to not apply a profile on a node. Two profiles mapping to the same user name on a node is an error.

`my.lib`, `my.node`, `my.nodes`, `my.nodesBy`, `my.inputs'` and `my.pkgs` are available to the home manager configuration too. And `my.modules` contains the modules defined in `modules/home` (see above), the bundles' included.

## Secrets Management

You are free to use any nix secret solutions, but Nixverse provides some automation for [sops-nix](https://github.com/Mic92/sops-nix). It's chosen over others because it enables easy implementation of secret cascading and it also supports embedding secrets in files.

### Sops Secrets and Cascading

To use sops-nix with Nixverse, you need to create a `.sops.yaml` file in the flake directory:

```yaml
# .sops.yaml
creation_rules:
  - age: <age public key>
```

Where `<age public key>` corresponds to a private key in your `keys.txt` file (read the [sops manual](https://github.com/getsops/sops/blob/main/README.rst) on how to create the `keys.txt` file and where it lives.).

Run `nixverse secrets edit`, the `secrets.yaml` file in the flake directory will be decrypted and open in your text editor. This file contains all secrets for all nodes and groups. Its `nodes` key contains an object with node and group names as the keys, each has sops secrets as values.

After you save the file and exit your editor, each value in `secrets.yaml` will be encrypted with your age public key, with the keys staying readable, and for each listed node, this file will be created automatically in its directory:

- `secrets/default.yaml`: this file only contains the secrets nesting under the node and its ancestor groups, deeply merged and encrypted. The merging order is the same as the meta configuration. It's encrypted to the node's own age key (see [Host Keys](#host-keys)), so a node can't read the secrets of the others.

A key starting with `_` isn't written to the nodes' files.

```yaml
# opened secrets.yaml
nodes:
  database:
    dbPassword: mypassword
  web-server:
    acmeDnsCredential: xxxxx
```

```nix
# nodes/web-server/configuration.nix
{
  sops.secrets = {
    acmeDnsCredential = { };
  };
  security.acme.certs."example.com" = {
    dnsProvider = "cloudflare";
    credentialFiles = {
      CF_DNS_API_TOKEN_FILE = config.sops.secrets.acmeDnsCredential.path;
    };
  };
}
```

### Sharing a Secret between Nodes

A secret used by several nodes that don't share a group can be defined once, outside `nodes` in `secrets.yaml`, where it's given to no node:

```yaml
# opened secrets.yaml
cloudflareToken: xxxxx
nodes:
  database:
    dbPassword: mypassword
```

Then assign it to the nodes using it in a `secrets.nix` file next to `secrets.yaml`. This file isn't encrypted, it should only refer to secrets, not contain them:

```nix
# secrets.nix
{ my, ... }:
{
  nodes = {
    web-server.acmeDnsCredential = my.secrets.cloudflareToken;
    router.ddnsToken = my.secrets.cloudflareToken;
  };
}
```

`secrets.nix` is optional. It's either an attribute set, or a function returning one, taking `lib` and `my`, with `my.lib`, `my.inputs`, `my.nodes`, `my.nodesBy` and `my.secrets`. The attribute set is deeply merged over the content of `secrets.yaml`, and `my.secrets` is the merged result. The nodes' files are regenerated the next time you run `nixverse secrets edit`, or deploy, build or install the nodes.

### Encrypting and Decrypting Files

You can use `nixverse secrets encrypt` and `nixverse secrets decrypt` to encrypt/decrypt a file with your age key, or with `--node <name>`, with a node's.

The `sops-nix` module is automatically imported if the flake has its input. If a node's directory contains the `secrets/default.yaml` file, `sops.defaultSopsFile` points to it.

### Host Keys

A NixOS node that defines any sops-nix secret gets two keys, generated the first time it's built and kept as [artifacts](#generating-files-with-artifacts):

- `age-key`: a post-quantum age key, which everything only meant for the node is encrypted to. `sops.age.keyFile` points to it.
- `ssh-host-key`: its SSH host key, a post-quantum one, of type `ssh-mldsa44-ed25519`, which OpenSSH supports since 10.6. Its public key is `${my.artifacts.ssh-host-key.hosts.<node>.pubkey.path}/etc/ssh/ssh_host_mldsa44_ed25519_key.pub`, for `programs.ssh.knownHosts` for example. For the node to use no other, only list `/etc/ssh/ssh_host_mldsa44_ed25519_key` in `services.openssh.hostKeys`.

Both are kept in the node's `secrets/fs` directory, and the SSH host key's public key in its `fs` directory. They're copied to the node when installing or deploying it, before it activates, to `/etc/sops/age/key.txt` and `/etc/ssh`. For a node without secrets, ask for them with:

```nix
# nodes/web-server/configuration.nix
{ my, ... }:
{
  system.extraDependencies = [
    my.artifacts.age-key
    my.artifacts.ssh-host-key
  ];
}
```

The age key is encrypted to the master keys. Everything else of the node, including its SSH host key, is encrypted to the age key.

To replace a node's SSH host key, remove its file in `secrets/fs`, and deploy the node. To replace its age key, do the same with the age key's file, but since nothing can open what's encrypted to it anymore, first decrypt your own files in `secrets/fs` to encrypt them again afterwards, and remove those generated by artifacts, like the SSH host key, to have them generated anew.

### Generating Files with Artifacts

Some files have to be generated once and then kept, rather than rebuilt whenever they're needed, like keys and certificates. Define them as artifacts, in the `artifacts` directory of your flake or of a bundle. An artifact is written the way a package is, and can use the outputs of others:

```nix
# artifacts/ca.nix
{ mkArtifact, openssl }:
mkArtifact {
  name = "ca";
  outputs = {
    key = "secret";
    cert = "public";
  };
  nativeBuildInputs = [ openssl ];
  buildCommand = ''
    openssl req -x509 -newkey ed25519 -noenc -days 3650 -subj /CN=ca -keyout $key -out $cert
  '';
}
```

```nix
# artifacts/web-cert.nix
{
  mkArtifact,
  openssl,
  my,
}:
mkArtifact {
  name = "web-cert";
  outputs = {
    key = "secret";
    cert = "public";
  };
  nativeBuildInputs = [ openssl ];
  buildCommand = ''
    openssl req -x509 -newkey ed25519 -noenc -days 365 -subj /CN=web \
      -CA ${my.artifacts.ca.cert.path} -CAkey ${my.artifacts.ca.key.path} \
      -keyout $key -out $cert
  '';
  # Build it again when it expires within 30 days.
  checkPhase = ''
    openssl x509 -checkend $((30 * 86400)) -noout -in $cert
  '';
}
```

```nix
# nodes/web-server/configuration.nix
{ config, my, ... }:
{
  sops.secrets.web-key = my.artifacts.web-cert.key.sopsSecret;
  services.nginx.virtualHosts."example.com" = {
    onlySSL = true;
    sslCertificate = my.artifacts.web-cert.cert.path;
    sslCertificateKey = config.sops.secrets.web-key.path;
  };
}
```

Each output is one of these kinds:

| Kind                                        | What it is                                                                                                                                                                                                                    |
| ------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `public`                                    | A file or a directory, committed as it is.                                                                                                                                                                                    |
| `private`                                   | The same, but in the `private` directory, if there is one.                                                                                                                                                                    |
| `secret`                                    | A file, committed encrypted to the master keys in `.sops.yaml`, and again for each node using it, to only that node.                                                                                                          |
| `build`                                     | A file or a directory for using locally, never committed.                                                                                                                                                                     |
| `fs`, `private-fs`, `secret-fs`, `build-fs` | A directory laid out like a root file system, whose files are copied to the nodes that have the output in `system.extraDependencies`. They're committed, or not, the way the kind before `-fs` is, and `fs` is like `public`. |

Without a `private` directory, `private` and `private-fs` outputs are committed unencrypted in the flake itself, so make anything sensitive `secret` or `secret-fs`.

An `fs` or `private-fs` output also has a `path`, a directory with only its files.

An artifact made with `mkArtifact` is shared: every node using it gets the same outputs. To make separate ones for each node, use `mkHostArtifact`. It takes the same arguments, and `buildCommand` and `checkPhase` get the node's name as `$hostName`:

```nix
# artifacts/web-key.nix
{ mkHostArtifact, openssl }:
mkHostArtifact {
  name = "web-key";
  outputs = {
    out = "secret-fs";
    cert = "public";
  };
  nativeBuildInputs = [ openssl ];
  buildCommand = ''
    mkdir -p $out/etc/web
    openssl req -x509 -newkey ed25519 -noenc -subj /CN=$hostName -keyout $out/etc/web/key -out $cert
  '';
}
```

A node uses it like any other, and gets its own: `my.artifacts.web-key`. Those of another node are in `hosts`, like `my.artifacts.web-key.hosts.web-server.cert.path`, but a node can't have another's secrets or files. `nixverse artifacts build` takes both `web-key`, for every node, and `web-key-web-server`.

The files of the `fs`, `private-fs` and `secret-fs` outputs of such an artifact are kept with the node's own, in its `fs` and `secrets/fs` directories, and the secret ones are encrypted to the node's age key. Since everything there is copied to the node, an artifact with such an output is only built for the nodes that have it in `system.extraDependencies`, or by name. Nixverse never overwrites a file there that didn't come from the artifact. Those of a shared one are kept with its other outputs, the secret ones encrypted to the master keys.

A file that can be made again, like something downloaded, can be `build-fs`. One that can't, like a key, should be committed.

An artifact without `outputs` has one named `out`, which is `private` if it's defined in the `private` directory, and `public` otherwise.

`nixverse node build`, `deploy` and `install` first build the artifacts that are missing, whose definition changed, or whose `checkPhase` fails. `nixverse artifacts build` builds them on their own, by name or by the name of a directory under `artifacts`, and `nixverse artifacts gc` removes what's left of those no longer defined. The outputs are kept in `artifacts/results`, or in `private/artifacts/results` for all but the public ones if there is a `private` directory, so commit it.

## Private Configurations and Secrets

There are some configuration values that you probably don't want to expose to the world. For example, you network card's MAC address, your server's public IP address, etc. And even though your secrets are encrypted, you probably don't want to expose them either.

Nixverse allows you to put all these private info in a private git repo, and then references it as a submodule at the `private` directory in the flake directory.

The content of the submodule should replicate that of the outer flake directory thus allowing you to create private node/group configuration, packages, modules, bundles, artifacts etc. They will be deeply merged with the corresponding public ones with the private ones overriding the public ones.

Notice you can still refer to a private node configuration value, package or module etc from the public configuration, and the value will be used at the runtime. It's just the value or the content will not be visible to people who only has access to your public flake repo.

```nix
# nodes/hgl/configuration.nix
{ my, ... }: {
  networking.interfaces.lan.macAddress = my.nodes.current.lanMacAddress;
}
# private/nodes/hgl/node.nix
{
  lanMacAddress = "00:11:22:33:44:55";
}
```

`secrets.yaml` files and node keys, by default will be generated in the flake directory. But if the private directory exists, they will be generated inside it instead. `secrets.nix` can live in either, but not both.

## The `nixverse` Command Line Tool

The Nixverse CLI provides parallel deployments, secret management and NixOS and nix-darwin installation.

Run `nixverse help` to learn about its usage.

### Install the `nixverse` Command Line Tool

`my.pkgs` for configurations contains a `nixverse` package. You can put it in configuration `environment.systemPackages` or home manager configuration `home.packages` to make it available on the command line.

### Deploy Multiple Nodes in Parallel

After you have specified the `deploy` meta configuration for the nodes you want to deploy with remote deployment values. You can run `nixverse nodes deploy <name>...`, where ` <name>...` can be one or more node or group names, and the result descendant nodes will be deployed in parallel.

A remote NixOS node that activates its new system (a deploy without `--reboot` or `--dry-run`) switches back to its previous system by itself unless the deploy can reach it again afterwards, so a system that cuts off access undoes itself. Before activating, the deploy starts a unit on the node that waits, once the new system is active, for `deploy.confirmTimeout` seconds, or `--confirm-timeout` if given. The deploy then connects to the node anew, retrying until that time passes, and stops the unit. `--confirm-timeout 0` turns this off. If the deploy's own connection was lost while activating, whether activating succeeded is read from the node's journal. Each node is confirmed on its own, so nodes deployed in parallel don't wait for each other. A deploy with `--reboot` relies on the boot loader instead, for example systemd-boot's boot counting, to fall back to the previous system.

### Install NixOS and nix-darwin

The Nixverse CLI allows NixOS to be installed declaratively to a remote machine. Simply follow these steps:

1. Create a `disk-config.nix` file for your node. It contains [disko](https://github.com/nix-community/disko) options to partition the disk.
1. Boot the NixOS ISO image on the remote machine and make it accessible with SSH.
1. Specify the [`install` meta configuration](#special-node-meta-configuration-values) for your node. Set its SSH address to `install.targetHost` (or `deploy.targetHost`).
1. Run `nixverse nodes install <name>...`. If ` <name>...` contains more than one node, all of them will be installed in parallel. (This command simply invokes [nixos-anywhere](https://github.com/nix-community/nixos-anywhere)).

A node's `hardware-configuration.nix` is generated during installation. Pass `--no-generate-hardware-config` to skip it, which is useful when the node's hardware is already fully described by its configuration files.

For a Darwin node, running `nixverse nodes deploy` installs `nix-darwin` automatically. Make sure Nix itself is installed first and the meta configuration `deploy.local` is set to `true`.
