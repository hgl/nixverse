{ lib, services', ... }:
let
  # An instance evaluated again with more settings, as a test would, and its
  # server role on a probe evaluation.
  hello = services'.hello;
  extended = hello.extendModules { modules = [ { label = "extended"; } ]; };
  serverText =
    service:
    (lib.evalModules {
      modules = [
        service.config.roles.server
        {
          options.environment.etc = lib.mkOption {
            type = lib.types.attrsOf (
              lib.types.submodule { options.text = lib.mkOption { type = lib.types.str; }; }
            );
          };
          config._module.args.nodes = {
            current.name = "probe";
            services.hello.roles.client.hosts.node1 = { };
          };
        }
      ];
    }).config.environment.etc.hello-server.text;
in
{
  imports = [ hello.config.roles.client ];
  # A service's settings, outside its roles.
  environment.etc.hello-label.text = hello.config.label;
  environment.etc.hello-extended.text = builtins.toJSON {
    label = extended.config.label;
    name = hello.config.name;
    server = serverText extended;
    original = serverText hello;
  };
}
