{ services', ... }:
{
  imports = [
    services'.hello.config.roles.server
    services'.hi.config.roles.server
    services'.hi.config.roles.client
    services'.plain.config.roles.only
  ];
}
