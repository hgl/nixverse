# An instance of site with its own settings, on two machines, named after what
# its role gets on the first.
{ config, services', ... }:
let
  site = services'.site.extendModules { modules = [ { label = "custom"; } ]; };
in
{
  name = "site-${config.nodes.machine.environment.etc.site-out.text}";
  nodes.machine.imports = [ site.config.roles.web ];
  nodes.machine2.imports = [ site.config.roles.web ];
  testScript = "";
}
