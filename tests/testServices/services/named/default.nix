# Sets its name, which its key stays apart from.
{ name, ... }:
{
  name = "renamed";
  roles.only =
    { my, ... }:
    {
      environment.etc.named.text = "${name}, ${my.service.name} as ${my.service.config.name}";
    };
}
