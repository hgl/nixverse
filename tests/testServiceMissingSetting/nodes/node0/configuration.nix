# web has no default for `greeting`, so it's only for other services to build on.
{ services', ... }:
{
  imports = [ services'.web.config.roles.server ];
}
