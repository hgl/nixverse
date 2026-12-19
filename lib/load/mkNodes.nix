# Builds `my.nodes` and `my.nodesBy` from the hosts, the groups and the hosts'
# module graphs:
#
#   my.nodes.<name>                               every host and group
#   my.nodesBy.hosts.<name>                       every host
#   my.nodesBy.groups.<name>                      every group
#   my.nodesBy.services.<name>.roles.<role>       the hosts playing a role
#   my.nodesBy.modules.<name>                     the hosts importing a module
#
# Each host also gets:
#
#   node.modules.<name>                           true if the host imports it
#   node.services.<name>.roles.<role>             true if the host plays it
#
# with `my.node`, the host itself, added for each host. NixOS tests get the
# same for their machines, as hosts.
#
# Which hosts play a role or import a module comes from their module graphs:
# a role is imported under its key (see userServices), and a module is its
# files. Collecting a graph only reads imports, so a host's imports must not
# depend on these.
{
  lib,
  userServices,
  getUserModules,
}:
{
  hosts,
  groups ? { },
  # Each host's module graph, by name.
  graphs,
}:
let
  collect = lib.concatMap (
    module: lib.optionals (!module.disabled) ([ module ] ++ collect module.imports)
  );
  modulesOf = lib.mapAttrs (_: collect) graphs;
  # Attribute names can't refer to the store, and keys and files are only
  # compared.
  keysOf = lib.mapAttrs (
    _: modules:
    lib.genAttrs (map (module: builtins.unsafeDiscardStringContext (toString module.key)) modules) (
      _: true
    )
  ) modulesOf;
  filesOf = lib.mapAttrs (
    _: modules:
    lib.genAttrs (map (module: builtins.unsafeDiscardStringContext (toString module.file)) modules) (
      _: true
    )
  ) modulesOf;
  modulesByType = map getUserModules [
    "nixos"
    "darwin"
  ];
  moduleFiles = lib.mapAttrs (
    name: _: lib.unique (lib.concatMap (modules: modules.${name}.imports or [ ]) modulesByType)
  ) (lib.foldl' (acc: modules: acc // modules) { } modulesByType);
  enrichedHosts = lib.mapAttrs (
    hostName: host:
    host
    // {
      modules = lib.concatMapAttrs (
        moduleName: files:
        lib.optionalAttrs
          (lib.any (file: filesOf.${hostName} ? ${builtins.unsafeDiscardStringContext (toString file)}) files)
          {
            ${moduleName} = true;
          }
      ) moduleFiles;
      services = lib.concatMapAttrs (
        serviceName: service:
        let
          roles = lib.concatMapAttrs (
            role: _:
            lib.optionalAttrs (keysOf.${hostName} ? "nixverse-service:${serviceName}:${role}") {
              ${role} = true;
            }
          ) service.config.roles;
        in
        lib.optionalAttrs (roles != { }) {
          ${serviceName} = {
            inherit roles;
          };
        }
      ) userServices;
    }
  ) hosts;
  hostsWhere = has: lib.filterAttrs (name: _: has name) enrichedHosts;
in
{
  nodes = enrichedHosts // groups;
  nodesBy = {
    hosts = enrichedHosts;
    inherit groups;
    services = lib.mapAttrs (name: service: {
      roles = lib.mapAttrs (
        role: _: hostsWhere (host: keysOf.${host} ? "nixverse-service:${name}:${role}")
      ) service.config.roles;
    }) userServices;
    modules = lib.mapAttrs (
      _: files:
      hostsWhere (
        host: lib.any (file: filesOf.${host} ? ${builtins.unsafeDiscardStringContext (toString file)}) files
      )
    ) moduleFiles;
  };
}
