# Nixverse

Filesystem-based nix flake framework for multi-node configurations, cascading secrets management, parallel deployments, etc.

Nixverse eliminates 99% of your glue code by bringing Convention over Configuration to Nix — just like Rails did for web development. Simply place files in the right locations, and tools like `nixos-rebuild switch` will just work — no manual imports required.

Note: Nixverse is still alpha software. It may be full of holes and APIs may be changed without backward-compatibility. I'd love to have people give it a try, but please keep that in mind. :)

## Features

Nixverse is designed to manage all your nix configurations, so it’s uniquely positioned to offer a lot of features:

- Define nodes under `nixosConfigurations`/`darwinConfigurations` from files.
- Define nestable groups for nodes.
- Allow nodes to reference each other's configuration.
- Allow each node to select its own nixpkgs channel.
- Deploy multiple nodes in parallel.
- Define cascading and cross-referencing secrets for groups and nodes.
- Import configurations and secrets from a private repo.
- Define custom lib functions, packages and modules.
- Define Home Manager configurations from files.
- Install NixOS and nix-darwin with a single command.
- And more.

## Quick Start

First, let's make your flake load Nixverse:

Create `flake.nix` with the following content:

```nix
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixverse = {
      url = "github:hgl/nixverse";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };
  outputs =
    inputs@{ nixverse, ... }:
    nixverse.lib.load {
      inherit inputs;
      flakePath = ./.;
    };
}
```

Now your directory structure becomes meaningful to Nix. (`flakePath = ./.` is necessary due to [a nix limitation](https://github.com/hercules-ci/flake-parts/issues/148).)

Let’s walk through some common tasks that Nixverse makes easier.

### Define and Deploy a Host

A host is simply a single machine, defined by placing a `configuration.nix` file under a directory in `nodes/` (at any nesting depth, e.g. `nodes/<hostName>/configuration.nix`). The folder name `<hostName>` serves as a handle to refer to the machine and its default host name (which can be overridden in its configuration).

Add a `meta.nix` file in the host's directory (or in any ancestor folder) to specify `system` (e.g. `x86_64-linux` or `aarch64-darwin`) and `channel`. The `system` value sets `nixpkgs.hostPlatform`, and determines whether the machine uses NixOS or [nix-darwin](https://github.com/nix-darwin/nix-darwin). The `channel` value decides which flake inputs are made available to the host.

```nix
# nodes/hgl/meta.nix
{
  system = "x86_64-linux";
  channel = "unstable";
}
```

Notice in `flake.nix` we used a flake input named `nixpkgs-unstable`. The `-unstable` suffix matches the node's `channel` and is how the node selects its nixpkgs version.

Next, create the NixOS configuration file `configuration.nix` under the node's directory:

```nix
# nodes/hgl/configuration.nix
{
  boot.loader.systemd-boot.enable = true;
  services.openssh.enable = true;
  # Add your own NixOS configuration
}
```

That’s it! Now you can activate the configuration:

```bash
$ nixos-rebuild switch --flake '<path/to/flake>#hgl'
```

### Define and Deploy a Group of Nodes

A group is a directory under `nodes/` (or nested inside another group's `nodes/`) that contains child hosts or subgroups in its own `nodes/` subfolder. A group uses the exact same file layout as a host — `meta.nix`, `configuration.nix`, `users/`, `fs/`, etc. — and those files apply to all descendant hosts. Standard NixOS module priority rules (`lib.mkDefault`, `lib.mkOverride`, `lib.mkForce`) apply to `meta.nix` just as they do to `configuration.nix`.

```nix
# nodes/cluster/meta.nix
{ lib, ... }:
{
  system = lib.mkDefault "x86_64-linux";
  channel = lib.mkDefault "stable";
}

# nodes/cluster/nodes/server1/configuration.nix
{ }

# nodes/cluster/nodes/server2/meta.nix
{
  channel = "unstable";
}

# nodes/cluster/nodes/server2/configuration.nix
{ }

# nodes/cluster/nodes/mac/meta.nix
{
  system = "aarch64-darwin";
}

# nodes/cluster/nodes/mac/configuration.nix
{ }
```

The contents of `meta.nix` files are called meta configuration in Nixverse. See [the reference for the available options](./doc/reference.md#special-node-meta-configuration-values).

Add the relevant flake inputs so nodes can use the nixpkgs channel they specify:

```diff
# flake.nix
{
  inputs = {
    nixpkgs-unstable.url = ...
+   nixpkgs-stable-nixos.url = "github:NixOS/nixpkgs/nixos-24.05";
+   nixpkgs-stable-darwin.url = "github:NixOS/nixpkgs/nixos-24.05-darwin";
    nixverse = ...
  };
  outputs = ...
}
```

The `-stable-nixos` and `-stable-darwin` suffixes are required. `stable` matches the host's `channel`, and `nixos`/`darwin` are inferred from the host's `system` value. The OS suffix is necessary because the stable nixpkgs channels are OS-specific.

We then define a shared configuration for the three machines in `nodes/cluster/configuration.nix`:

```nix
# nodes/cluster/configuration.nix
{ pkgs, my, ... }: {
  boot.loader.grub.enable = my.node.meta.os != "darwin";
  services.openssh.enable = my.node.meta.os != "darwin";

  environment.systemPackages = [ pkgs.rsync ];
}
```

```nix
# nodes/cluster/nodes/mac/configuration.nix
{
}
```

`my.nodes` puts every host and group in one flat namespace (`my.nodes.<name>`), letting you access any host's meta (`my.nodes.server1.meta`) and configuration (`my.nodes.server1.config`), or any group (`my.nodes.cluster.hosts`). `my.node` refers to the current host, and `my.nodesBy` indexes hosts by role (`my.nodesBy.services.<name>.roles.<role>`), custom module (`my.nodesBy.modules.<name>`), or type (`my.nodesBy.hosts`, `my.nodesBy.groups`).

You can now activate the three servers:

```bash
# On server1
$ nixos-rebuild switch --flake <path/to/flake>#server1
# On server2
$ nixos-rebuild switch --flake <path/to/flake>#server2
# On mac
$ darwin-rebuild switch --flake <path/to/flake>#mac
```

There is a problem though. In order to activate them like this, you need to copy the flake directory to each server and activate them locally. Thankfully, Nixverse defines a default [flake app](https://nix.dev/manual/nix/2.18/command-ref/new-cli/nix3-run#apps) that allows not only remote deployment, but also in parallel. We just need to specify each server's address:

```diff
# nodes/cluster/nodes/server1/meta.nix
+{
+  deploy.targetHost = "10.0.0.1";
+}

# nodes/cluster/nodes/server2/meta.nix
{
  channel = "unstable";
+ deploy.targetHost = "10.0.0.2";
}
```

Now run

```
$ nix run . node deploy cluster
```

Nixverse will use `nixos-rebuild` to deploy to `server1` and `server2` remotely and `darwin-rebuild` for `mac`, all in parallel.

### A Real-World Example

Let's end the Quick Start section with a more involved, real-world example — a simplified version of what I've done in [my own Nix configs](https://github.com/hgl/configs).

We’ll do the following:

1. Define two groups of machines: `servers` and `routers`.
1. Define their accepted SSH public keys at a central place.
1. Define secrets centrally and let each node safely use them.
1. Define a Home Manager user and have it use a custom module.
1. Install NixOS with this configuration to all machines in parallel.

You might expect these steps to take a long time, but as you’ll see, Nixverse can significantly speed up the process.

We first define the two groups:

```nix
# nodes/servers/meta.nix
{ lib, ... }:
{
  system = lib.mkDefault "x86_64-linux";
  channel = lib.mkDefault "unstable";
}

# nodes/servers/configuration.nix
{
  boot.loader.grub.enable = true;
}

# nodes/servers/nodes/server1/configuration.nix
{ }

# nodes/servers/nodes/server2/configuration.nix
{ }
```

```nix
# nodes/routers/meta.nix
{ lib, ... }:
{
  system = lib.mkDefault "x86_64-linux";
  channel = lib.mkDefault "unstable";
}

# nodes/routers/configuration.nix
{
  boot.loader.systemd-boot.enable = true;
  services.pppd = {
    enable = true;
    peers.wan.config = ''
      plugin pppoe.so
      name pppoe-username
    '';
  };
}

# nodes/routers/nodes/router1/configuration.nix
{ }

# nodes/routers/nodes/router2/configuration.nix
{ }
```

For simplicity, each node shares its group’s configuration.

We then add SSH access to all nodes via `nodes/configuration.nix`:

```nix
# nodes/configuration.nix
{
  users.users.root = {
    # Your public ssh key that is accepted by all nodes
    openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA..." ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
}
```

We can of course define a NixOS module instead and have each group import it, but as the number of such nodes and groups increases, it can be difficult to track which nodes and groups have imported the module.

Each router needs both the PPPOE username and password to gain internet access, but we've so far refrained from directly specifying the password because everything in Nix is world-readable. We need a proper secrets solution.

There are many such solutions for Nix. You can use any one you like. Nixverse provides seamlessly (but optional) integration with [sops-nix](https://github.com/Mic92/sops-nix).

A few things need to exist before `sops-nix` can be used:

Create a master age key for `sops`:

```
age-keygen -o ~/.config/sops/age/keys.txt
```

Add the displayed public key to a `.sops.yaml` file in your flake root:

```yaml
creation_rules:
  - age: <your age public key>
```

That's all. It gives `sops` access to both the public and private keys.

Now we can specify the PPPOE password by running:

```
$ nix run . secrets edit
```

This will open a YAML file with your text editor. Change the content to:

```yaml
nodes:
  routers:
    pppoePassword: mypassword
```

Save and exit the editor and Nixverse will:

1. Encrypt each value in the file with the master age key, saved to `secrets.yaml` in the flake root. The keys stay readable.
1. For each node eventually contains any secret, generate a SSH host key in its directory. In this case it's `router1` and `router2`.
1. Encrypt each node's secrets with the SSH host key, saved to `secrets/default.yaml` in the node's directory.
1. Import the `sops-nix` module and set `sops.defaultSopsFile` to that file.

At runtime, `sops-nix` will write the password to a file, which will be be loaded into `pppd`:

```diff
# nodes/routers/common/configuration.nix
{
  ...
  services.pppd = ...
+ environment.etc."ppp/pap-secrets" = {
+   mode = "0600";
+   text = "pppoe-username * @${config.sops.secrets.pppoePassword.path} *";
+ };
}
```

Add the `sops-nix` flake input:

```diff
# flake.nix
{
  inputs = {
    ...
    nixpkgs-stable-darwin.url = ...
+   sops-nix-unstable = {
+     url = "github:Mic92/sops-nix";
+     inputs.nixpkgs.follows = "nixpkgs-unstable";
+   };
    nixverse = ...
  };
  outputs = ...
}
```

And now the routers can establish PPPOE connections without the password being world-readable.

We now turn our eyes to per-user configuration. Home Manager is a popular module for that. It can configure software that NixOS doesn't provide options for. The Helix text editor is a good example. To use Home Manager in Nixverse, you simply create `users/<name>/home.nix` or `users/<name>/home/default.nix` in a node's (or a group's `common`) directory:

```nix
# nodes/servers/common/users/root/home.nix
{
  osConfig,
  ...
}:
{
  programs.helix = {
    enable = true;
    defaultEditor = true;
  };
  home.stateVersion = osConfig.system.stateVersion;
}
```

Again, add the Home Manager flake input:

```diff
# flake.nix
{
  inputs = {
    ...
    sops-nix-unstable = ...
+   home-manager-unstable = {
+     url = "github:nix-community/home-manager";
+     inputs.nixpkgs.follows = "nixpkgs-unstable";
+   };
    nixverse = ...
  };
  outputs = ...
}
```

That's it. Home Manager is now enabled for the root user, who uses Helix as the default editor.

There is one final improvement we can make. On servers, we want the shell prompt to show the host name, so we always know which machine we’re on. To do this, we’ll write a module and have the servers import it:

```nix
# modules/home/fish.nix
{
  programs.fish = {
    enable = true;
    functions = {
      fish_prompt = "printf '%s❯ ' (prompt_hostname)";
    };
  };
}
```

In this case a Home Manager module is created, you can easily create other types of modules at `modules/nixos`, `modules/darwin`, etc.

We could import this module directly using a relative path, but that quickly becomes painful. Instead, we’ll use `my.modules`, which Nixverse provides to modules:

```diff
# nodes/servers/common/users/root/home.nix
{
  osConfig,
+ my,
  ...
}:
{
+ imports = [ my.modules.fish ];
  programs.helix = ...
  ...
}
```

Inside a Home Manager module, `my.modules` contains all modules under `modules/home`. The same applies to `modules/nixos`, `modules/darwin`, etc.

We finally have a configuration we are happy with for all four nodes. But what if the machines are brand new and don’t have NixOS installed yet? How do you deploy to a machine that isn’t already running NixOS?

Fear not — Nixverse can install NixOS remotely and activate the configuration in one go. Under the hood, it uses [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) to do this.

In order to install NixOS, we need to tell Nixverse how to partition the hard drive. This is done by providing a `disk-config.nix` file in the node's directory (or group's `common` directory if all nodes share the same partition layout and the hard disks live at the same location) . This file is written using the [disko](https://github.com/nix-community/disko) module.

```nix
# nodes/servers/common/disk-config.nix
# nodes/routers/common/disk-config.nix
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/sda"; # Make sure it points to the correct disk
    content = {
      type = "gpt";
      partitions = {
        esp = {
          type = "EF00";
          size = "512M";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
          };
        };
        root = {
          size = "100%";
          content = {
            type = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };
}
```

And of course, don’t forget to add the `disko` flake input. (If you're wondering why we don't need to add the `nixos-anywhere` flake input. It's because it's simply a command line tool, which is included in Nixverse's own flake inputs):

```diff
{
  inputs = {
    ...
    home-manager-unstable = ...
+   disko-unstable = {
+     url = "github:nix-community/disko";
+     inputs.nixpkgs.follows = "nixpkgs-unstable";
+   };
    nixverse = ...
  };
  outputs = ...
}
```

We are finally done! To install NixOS on each machine, they need to first boot the official NixOS installer, i.e., the iso file. Once finished, we need to ssh into them as a root. To do that, one manual step is required. On each machine, either set a root password with `sudo passwd` or download your public ssh key and append it to `/root/.ssh/authorized_keys`.

As a final step, we need to tell Nixverse the address of each machine to install:

```nix
# nodes/servers/server1/meta.nix
{ install.targetHost = "root@1.1.1.1"; }

# nodes/servers/server2/meta.nix
{ install.targetHost = "root@2.2.2.2"; }

# nodes/routers/router1/meta.nix
{ install.targetHost = "root@3.3.3.3"; }

# nodes/routers/router2/meta.nix
{ install.targetHost = "root@4.4.4.4"; }
```

Notice we use `install.targetHost` this time. That address is for installing specifically, and `root` is also explicit specified.

Now we’re ready to install the configured NixOS to all machines in parallel.

```
$ nix run . node install servers routers
```

This command will partition each disk, transfer all required packages and the generated ssh host keys, and activate the full configuration — all in one shot.

And that’s it. Four freshly installed machines, fully configured, secrets encrypted, users provisioned, ready to rock and roll.

## Directory Structure Overview

A typical Nixverse-managed flake looks like this:

```
your-flake/
├─ nodes/
│  ├─ meta.nix
│  ├─ configuration.nix
│  ├─ your-host-name/
│  │  ├─ meta.nix
│  │  ├─ configuration.nix
│  │  └─ users/
│  │     └─ your-user-name/
│  │        └─ home.nix
│  ├─ your-group-name/
│  │  ├─ meta.nix
│  │  ├─ configuration.nix
│  │  ├─ users/
│  │  └─ nodes/
│  │     └─ your-subnode-name/
│  │        ├─ meta.nix
│  │        ├─ configuration.nix
│  │        └─ users/
├─ lib/
├─ outputs/
│  ├─ flake/
│  └─ perSystem/
├─ pkgs/
├─ modules/
│  ├─ os/
│  ├─ nixos/
│  ├─ darwin/
│  └─ home/
├─ services/
├─ bundles/
│  └─ your-bundle-name/
│     ├─ pkgs/
│     ├─ modules/
│     └─ services/
├─ private/ (replicates the structure of your-flake/)
│  ├─ secrets.yaml
│  ├─ nodes/
│  ├─ lib/
│  ├─ outputs/
│  │  ├─ flake/
│  │  └─ perSystem/
│  ├─ pkgs/
│  ├─ modules/
│  ├─ services/
│  └─ bundles/
├─ flake.nix
└─ flake.lock
```

- **nodes**: hosts and arbitrarily nested groups, one per folder (groups put child hosts/groups in a `nodes/` subfolder; hosts have `configuration.nix` without child nodes)
  - **meta.nix**: NixOS module defining `system`, `channel`, `deploy`, `install`, `users`, etc.; cascades down groups using standard module priorities (`lib.mkDefault`, `lib.mkOverride`, `lib.mkForce`)
  - **configuration.nix**: NixOS or nix-darwin configuration (shared by descendant hosts when placed in a group or `nodes/`)
  - **home.nix**: [Home Manager](https://github.com/nix-community/home-manager) configuration
- **lib**: custom lib functions
- **outputs**: custom flake outputs; files under `flake/` define top-level outputs, and files under `perSystem/` define system-indexed outputs for the systems passed to `nixverse.lib.load`
- **pkgs**: custom packages
- **modules**: custom modules, with `os` shared by NixOS and Darwin and other sub-directories corresponding to specific module types
- **services**: things that run on one or more nodes, each node importing the roles it plays, through `my.services`
- **bundles**: things made of packages, modules and services that belong together; each bundle can contain **pkgs**, **modules** and **services**, which are with the flake's own in `my.pkgs`, `my.modules` and `my.services`
- **private**: git submodule for a private repo, for previously mentioned things you want to keep private
  - **secrets.yaml**: [sops](https://github.com/getsops/sops) secrets (using [sops-nix](https://github.com/Mic92/sops-nix))

## Reference

Read the [reference](./doc/reference.md) to learn more.
