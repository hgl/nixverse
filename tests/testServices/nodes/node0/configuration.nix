{ my, ... }:
{
  imports = [
    my.services.hello.config.roles.server
    my.services.hi.config.roles.server
    my.services.hi.config.roles.client
    my.services.plain.config.roles.only
  ];
}
