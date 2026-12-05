{ services', ... }:
{
  imports = [
    services'.lonely.config.roles.server
    services'.named.config.roles.only
  ];
}
