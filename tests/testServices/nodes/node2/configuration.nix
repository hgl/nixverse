{ my, ... }:
{
  imports = [
    my.services.lonely.config.roles.server
    my.services.named.config.roles.only
  ];
}
