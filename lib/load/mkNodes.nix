# Builds `my.nodes` and `my.nodesBy` from the hosts, the groups and the hosts'
# module graphs:
#
#   my.nodes.<name>                               every host and group
#   my.nodesBy.hosts.<name>                       every host
#   my.nodesBy.groups.<name>                      every group
#   my.nodesBy.services.<name>.roles.<role>       the hosts playing a role
#   my.nodesBy.modules.<name>                     the hosts importing a module
#   my.nodesBy.artifacts.<name>.<output>          the hosts using an artifact's
#                                                 secret output
#
# with `my.node`, the host itself, added for each host. NixOS tests get the
# same for their machines, as hosts.
#
# Which hosts play a role or import a module comes from their module graphs: a
# role is imported under its key (see userServices), and a module is its
# files. Collecting a graph only reads imports, so a host's imports must not
# depend on these. Which hosts use an artifact's secret output comes from their
# sops-nix secrets, which must not depend on it. Only the outputs some host
# uses are there.
{
  lib,
  lib',
  userServices,
  userModules,
}:
{
  hosts,
  groups ? { },
  # Each host's module graph, by name.
  graphs,
}:
let
  # The keys and files of each host's modules. Attribute names can't refer to
  # the store, and keys and files are only compared.
  nodeModuleKeys = lib.mapAttrs (
    _: graph:
    lib'.concatMapModuleGraphToAttrs (module: {
      ${builtins.unsafeDiscardStringContext (toString module.key)} = true;
    }) graph
  ) graphs;
  nodeModuleFiles = lib.mapAttrs (
    _: graph:
    lib'.concatMapModuleGraphToAttrs (module: {
      ${builtins.unsafeDiscardStringContext (toString module.file)} = true;
    }) graph
  ) graphs;
  # The files of each custom module, nixos or darwin. A module in
  # `modules/os` is both, with the same files.
  allModuleFiles = lib.zipAttrsWith (_: modules: lib.unique (lib.concatMap (m: m.imports) modules)) [
    userModules.nixos
    userModules.darwin
  ];
  # The hosts playing a service's role.
  filterHostsByServiceRole =
    name: role:
    lib.filterAttrs (
      hostName: _: nodeModuleKeys.${hostName} ? "nixverse:service:${name}:${role}"
    ) hosts;
  # The hosts importing any of the files.
  filterHostsByModuleFiles =
    files:
    lib.filterAttrs (
      hostName: _:
      lib.any (
        file: nodeModuleFiles.${hostName} ? ${builtins.unsafeDiscardStringContext (toString file)}
      ) files
    ) hosts;
in
{
  nodes = hosts // groups;
  nodesBy = {
    inherit hosts groups;
    services = lib.mapAttrs (name: service: {
      roles = lib.mapAttrs (role: _: filterHostsByServiceRole name role) service.config.roles;
    }) userServices;
    modules = lib.mapAttrs (_: files: filterHostsByModuleFiles files) allModuleFiles;
    # `{ <name>.<output>.<hostName> = host; }` for each output each host uses,
    # merged.
    artifacts =
      lib.zipAttrsWith (_: outputs: lib.zipAttrsWith (_: hosts: lib.mergeAttrsList hosts) outputs)
        (
          lib.concatLists (
            lib.mapAttrsToList (
              hostName: host:
              map (secret: { ${secret.name}.${secret.output}.${hostName} = host; }) (
                lib'.getArtifactSecrets host.config
              )
            ) hosts
          )
        );
  };
}
