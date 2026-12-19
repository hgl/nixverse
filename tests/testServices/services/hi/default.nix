# Uses the same role files as hello, on the same node as hello's server, and
# adds to the server role.
{
  imports = [ ../web ];
  greeting = "hi";
  label = "custom";
  roles.server =
    { my, ... }:
    {
      environment.etc."${my.service.name}-extra".text = "extra for ${my.service.config.greeting}";
    };
}
