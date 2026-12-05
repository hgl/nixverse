{ services', ... }:
{
  imports = [ services'.lonely.config.roles.server ];
}
