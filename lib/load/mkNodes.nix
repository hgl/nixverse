# What configurations get as `my.nodes`, from the hosts, the groups and the
# hosts' module graphs:
#
#   my.nodes.hosts.<name>                         the hosts
#   my.nodes.groups.<name>                        the groups
#   my.nodes.services.<name>.roles.<role>.hosts   the hosts playing a role
#   my.nodes.modules.<name>.hosts                 the hosts importing a module
#
# with `my.nodes.current`, the host itself, added for each host. NixOS tests get
# the same for their machines, as hosts.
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
  # Attribute names can't refer to the store, and keys and files are only
  # compared.
  discard = builtins.unsafeDiscardStringContext;
  collect = lib.concatMap (
    module: lib.optionals (!module.disabled) ([ module ] ++ collect module.imports)
  );
  modulesOf = lib.mapAttrs (_: collect) graphs;
  keysOf = lib.mapAttrs (
    _: modules: lib.genAttrs (map (module: discard (toString module.key)) modules) (_: true)
  ) modulesOf;
  filesOf = lib.mapAttrs (
    _: modules: lib.genAttrs (map (module: discard (toString module.file)) modules) (_: true)
  ) modulesOf;
  hostsWhere = has: lib.filterAttrs (name: _: has name) hosts;
  modulesByType = map getUserModules [
    "nixos"
    "darwin"
  ];
in
{
  inherit hosts groups;
  services = lib.mapAttrs (name: service: {
    roles = lib.mapAttrs (role: _: {
      hosts = hostsWhere (host: keysOf.${host} ? "nixverse-service:${name}:${role}");
    }) service.config.roles;
  }) userServices;
  modules = lib.mapAttrs (
    name: _:
    let
      files = lib.unique (lib.concatMap (modules: modules.${name}.imports or [ ]) modulesByType);
    in
    {
      hosts = hostsWhere (host: lib.any (file: filesOf.${host} ? ${discard (toString file)}) files);
    }
  ) (lib.foldl' (acc: modules: acc // modules) { } modulesByType);
}
