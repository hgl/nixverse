# The services in `services` directories, the flake's and the bundles', by
# name (see genUserPathAttrs), which configurations get as `my.services`. A
# private service replaces the public one with the same name.
#
# Like lib.evalModules, and nixpkgs' nixosSystem, each is its evaluation: its
# `config`, with the service's settings and each role's module in
# roles.<role>, ready to be imported, its `options`, and `extendModules`,
# which evaluates it again with more modules, such as a test's settings.
#
# A service is a module of its own kind. Like a submodule in attrsOf, it gets
# its name, the key it has in `my.services`, as the `name` argument, and has a
# `name` option, which defaults to it, for naming what it creates. It declares
# its settings as options, sets them, and lists its roles in `roles`, each a
# module (usually a file) for the nodes playing that part. It can import
# other services to build on them, and defining a role they have adds to it.
#
# A role is imported with the service in `my.service`:
#
#   my.service.name     the service's key in `my.services`
#   my.service.config   its configuration, as above, from the evaluation the
#                       role comes from, extended or not
#   my.service.nodes    the hosts playing each of its roles, by role name
#                       (from `my.nodesBy.services.<name>.roles`)
#
# Each role is imported under a key unique to its service and role,
# nixverse:service:<name>:<role>, which is how `my.nodesBy.services` finds the
# nodes playing it, in their module graphs (see mkNodes).
{
  lib,
  inputs,
  userLib,
  genUserPathAttrs,
}:
let
  isFile = value: lib.isPath value || lib.isString value;
  evalService =
    name: path:
    let
      # A deferredModule, like the nixpkgs type: a module for the nodes, which
      # every definition of the role adds to. Merged into what nodes import
      # instead, with the service of the evaluation it's in as `my.service`,
      # under its key.
      roleType =
        service:
        lib.mkOptionType {
          name = "role";
          description = "role module";
          descriptionClass = "noun";
          inherit (lib.types.deferredModule) check;
          merge =
            loc: defs:
            let
              role = lib.last loc;
            in
            {
              key = "nixverse:service:${name}:${role}";
              _file = "${path}#roles.${role}";
              imports = map (def: withService service role def) defs;
            };
        };
      rolesModule =
        { config, ... }:
        {
          options.name = lib.mkOption {
            type = lib.types.nonEmptyStr;
            default = name;
            defaultText = lib.literalExpression "name";
            description = ''
              The name of the service, for naming what it creates. Its key in
              `my.services` by default.
            '';
          };
          options.roles = lib.mkOption {
            type = lib.types.attrsOf (roleType {
              inherit name;
              config = lib.mapAttrs (
                setting: value:
                builtins.addErrorContext "while evaluating `${setting}` of the service `${name}`" value
              ) config;
            });
            default = { };
            description = ''
              The roles of the service, each a module for the nodes playing
              that part, imported with the service as `my.service`.
            '';
          };
        };
      # A role file is loaded here rather than imported by path, so that two
      # services sharing one file each get their own copy.
      withService =
        service: role: def:
        let
          module = if isFile def.value then import def.value else def.value;
          functionArgs = lib.functionArgs module;
          wantsMy = functionArgs == { } || functionArgs ? my;
        in
        {
          _file = if isFile def.value then toString def.value else "${def.file}, via option roles.${role}";
          imports = [
            (
              if lib.isFunction module && wantsMy then
                lib.setFunctionArgs (
                  args:
                  module (
                    args
                    // {
                      my = args.my // {
                        service =
                          service
                          // lib.optionalAttrs (args.my ? nodesBy) {
                            nodes = args.my.nodesBy.services.${name}.roles;
                          };
                      };
                    }
                  )
                ) functionArgs
              else
                module
            )
          ];
        };
    in
    lib.evalModules {
      class = "nixverse-service";
      specialArgs = {
        my = {
          lib = userLib;
          inherit inputs;
        };
      };
      modules = [
        { _module.args.name = name; }
        rolesModule
        path
      ];
    };
in
lib.mapAttrs (name: paths: evalService name (lib.head paths)) (genUserPathAttrs "services")
