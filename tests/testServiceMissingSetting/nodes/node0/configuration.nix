# web has no default for `greeting`, so it's only for other services to build on.
{ my, ... }:
{
  imports = [ my.services.web.config.roles.server ];
}
