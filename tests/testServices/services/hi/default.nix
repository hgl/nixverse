# Uses the same role files as hello, on the same node as hello's server, and
# adds to the server role.
{
  imports = [ ../web ];
  greeting = "hi";
  label = "custom";
  roles.server =
    { service, ... }:
    {
      environment.etc."${service.name}-extra".text = "extra for ${service.config.greeting}";
    };
}
