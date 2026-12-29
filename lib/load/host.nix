{
  lib,
  lib',
  userFlakePath,
  userLib,
  getUserPkgs,
  getUserInputs,
  userModules,
  userServices,
  getUserArtifacts,
  userNodes,
  rawNode,
}:
let
  hostName = rawNode.name;
  inherit (userNodes) nodes nodesBy;
  host = nodes.${hostName};
  parent = if rawNode.parentName == null then null else nodes.${rawNode.parentName};
  ancestors = n: if n.parent == null then [ ] else ancestors n.parent ++ [ n.parent ];
  groupDirs = map (g: g.dir) (ancestors { inherit parent; });
  # What the host's meta configuration gets as `my`.
  metaMy = {
    lib = userLib;
    node = host;
    inherit
      inputs'
      nodes
      nodesBy
      ;
  };
  # What the host's configurations get as `my`.
  #
  # The packages and the artifacts are built with the configuration's nixpkgs,
  # which only the configuration itself knows. Importing a module or a role
  # doesn't need them, so they can still come with the arguments imports are
  # resolved with.
  my =
    metaMy
    // {
      modules = userModules.${os};
      services = userServices;
      pkgs = getUserPkgs {
        inherit inputs';
        inherit (configuration) pkgs;
      };
      artifacts = getUserArtifacts {
        inherit
          inputs'
          nodes
          nodesBy
          hostName
          ;
        inherit (configuration) pkgs;
      };
    }
    // lib.optionalAttrs (lib.pathExists "${userFlakePath}/private") {
      privatePath = "${userFlakePath}/private";
    };
  inherit (metaConfig) os channel system;
  metaConfig =
    let
      inherit
        (lib.evalModules {
          specialArgs = {
            my = metaMy;
          };
          modules = [
            ./modules/nixos/assertions.nix
            ./modules/nixos/meta.nix
            {
              users = lib.mapAttrs (_: _: { }) homeFiles;
            }
          ]
          ++ map (
            def:
            args:
            {
              _file = def.file;
            }
            // lib.toFunction def.value {
              inherit (args) lib my;
            }
          ) rawNode.defs;
        })
        config
        options
        ;
    in
    assert lib.assertMsg (
      options.channel.isDefined
    ) "Missing required meta configuration `channel` for host `${hostName}`";
    assert lib.assertMsg (
      options.system.isDefined
    ) "Missing required meta configuration `system` for host `${hostName}`";
    lib.asserts.checkAssertWarn config.assertions config.warnings (
      lib.removeAttrs config [
        "assertions"
        "warnings"
      ]
    );
  inputs' = getUserInputs {
    inherit system channel;
  };
  baseModule =
    {
      lib,
      pkgs,
      config,
      ...
    }:
    {
      assertions = map (secret: {
        assertion = secret.built;
        message = "The secret output ${secret.output} of artifact ${secret.name} hasn't been built for this host yet, run: nixverse node build ${hostName}";
      }) (lib'.getArtifactSecrets config);
      # Not using lib.mkDefault because
      # 1. it's explicitly set by user
      # 2. hardware-configuration.nix already uses lib.mkDefault and can
      #    conflict
      nixpkgs.hostPlatform = system;
      networking.hostName = lib.mkDefault host.name;
      environment.systemPackages = [ pkgs.rsync ]; # for fs sync support
    };
  configuration = mkConfiguration {
    specialArgs = {
      inherit my;
    };
    modules = [
      baseModule
    ]
    ++ configurationPaths
    ++ recursiveFindFiles "hardware-configuration.nix"
    ++ diskConfigPaths
    ++ lib.optional (diskConfigPaths != [ ]) (
      assert lib.assertMsg (inputs' ? disko)
        "Missing the flake input disko-${channel}${
          lib.optionalString (channel != "unstable") "-${os}"
        }, required by host ${hostName}";
      {
        imports = [ inputs'.disko.modules.disko ];
      }
    )
    # For any host, since it can also define secrets from artifacts. Without
    # secrets, it changes nothing.
    ++ lib.optionals (inputs' ? sops-nix) [
      inputs'.sops-nix.modules.sops
      {
        # Which artifact's output a secret is (see getUserArtifacts).
        options.sops.secrets = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options.artifact = lib.mkOption {
                type = lib.types.nullOr (lib.types.attrsOf lib.types.anything);
                default = null;
                internal = true;
              };
            }
          );
        };
      }
    ]
    ++ lib.optional (secretsPaths != null) (
      assert lib.assertMsg (inputs' ? sops-nix)
        "Missing the flake input sops-nix-${channel}${
          lib.optionalString (channel != "unstable") "-${os}"
        }, required by host ${hostName}";
      {
        # Copied into the store on its own. A path inside the flake's source
        # would make the host's system refer to the whole source, so every
        # deploy would copy the entire repository to the host.
        sops.defaultSopsFile = lib.mkDefault (
          builtins.path {
            path = secretsPaths;
            name = "${hostName}-secrets.yaml";
          }
        );
      }
    )
    ++ lib.optional (enabledHomeFiles != { }) (
      assert lib.assertMsg (inputs' ? home-manager)
        "Missing the flake input home-manager-${channel}${
          lib.optionalString (channel != "unstable") "-${os}"
        }, required by host ${hostName}";
      {
        imports = [ inputs'.home-manager.modules.home-manager ];
        home-manager = {
          useGlobalPkgs = lib.mkDefault true;
          useUserPackages = lib.mkDefault true;
          extraSpecialArgs = {
            my = {
              inherit (my)
                lib
                pkgs
                node
                nodes
                nodesBy
                ;
              inputs' = getUserInputs {
                inherit system channel;
                moduleType = "home";
              };
              modules = userModules.home;
            };
          };
          users = lib.mapAttrs' (
            key: paths:
            lib.nameValuePair metaConfig.users.${key}.name {
              imports = paths;
            }
          ) enabledHomeFiles;
        };
      }
    );
  };
  configurationPaths =
    let
      paths = recursiveFindFiles "configuration.nix";
    in
    assert lib.assertMsg (lib.length paths != 0) "Missing ${rawNode.path}/configuration.nix";
    paths;
  diskConfigPaths = lib.optionals (os == "nixos") (recursiveFindFiles "disk-config.nix");
  sshHostKeyPath =
    let
      paths =
        lib'.optionalPath "${rawNode.path}/secrets/fs/etc/ssh/ssh_host_ed25519_key"
        ++ lib'.optionalPath "${rawNode.privatePath}/secrets/fs/etc/ssh/ssh_host_ed25519_key";
      n = lib.length paths;
      path = lib.head paths;
    in
    assert lib.assertMsg (n <= 1) "Both ${path} and ${lib.elemAt paths 1} exist, only one is allowed";
    if n == 0 then
      null
    else
      assert lib.assertMsg (lib.pathExists "${path}.pub") "Missing SSH host pubkey: ${path}";
      path;
  secretsPaths =
    let
      paths =
        lib'.optionalPath "${rawNode.path}/secrets/default.yaml"
        ++ lib'.optionalPath "${rawNode.privatePath}/secrets/default.yaml";
      n = lib.length paths;
      path = lib.head paths;
    in
    assert lib.assertMsg (n <= 1) "Both ${path} and ${lib.elemAt paths 1} exist, only one is allowed";
    if n == 0 then null else path;
  mkConfiguration =
    args:
    {
      nixos = inputs'.nixpkgs.lib.nixosSystem;
      darwin =
        assert lib.assertMsg (inputs' ? nix-darwin)
          "Missing the flake input nix-darwin-${channel}${
            lib.optionalString (channel != "unstable") "-${os}"
          }, required by host ${hostName}";
        inputs'.nix-darwin.lib.darwinSystem;
    }
    .${os}
      args;
  recursiveFindFiles =
    fileName:
    lib'.optionalPath "${userFlakePath}/nodes/${fileName}"
    ++ lib'.optionalPath "${userFlakePath}/private/nodes/${fileName}"
    ++ lib.concatMap (
      groupDir:
      lib'.optionalPath "${userFlakePath}/${groupDir}/${fileName}"
      ++ lib'.optionalPath "${userFlakePath}/private/${groupDir}/${fileName}"
    ) groupDirs
    ++ lib'.optionalPath "${rawNode.path}/${fileName}"
    ++ lib'.optionalPath "${rawNode.privatePath}/${fileName}";
  homeFiles = lib'.genSubdirImportPathAttrsByNames [ "home" ] (
    lib.concatMap (groupDir: [
      "${userFlakePath}/${groupDir}/users"
      "${userFlakePath}/private/${groupDir}/users"
    ]) groupDirs
    ++ [
      "${rawNode.path}/users"
      "${rawNode.privatePath}/users"
    ]
  );
  enabledHomeFiles =
    let
      enabled = lib.filterAttrs (key: paths: metaConfig.users.${key}.enable) homeFiles;
      keysByName = lib.groupBy (key: metaConfig.users.${key}.name) (lib.attrNames enabled);
      collisions = lib.filterAttrs (name: keys: lib.length keys > 1) keysByName;
    in
    assert lib.assertMsg (collisions == { })
      "Host `${hostName}` maps multiple user profiles to the same user name: ${
        lib.concatStringsSep "; " (
          lib.mapAttrsToList (name: keys: "${lib.concatStringsSep ", " keys} -> ${name}") collisions
        )
      }";
    enabled;
in
lib.removeAttrs rawNode [
  "defs"
  "parentName"
]
// {
  meta = metaConfig;
  inherit parent;
  groups = if parent == null then { } else parent.groups // { ${parent.name} = parent; };
  inherit
    configuration
    diskConfigPaths
    sshHostKeyPath
    my
    ;
  inherit (configuration) config pkgs graph;
  lib = configuration.pkgs.lib;
}
