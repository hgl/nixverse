# Sets its name, which its key stays apart from.
{ name, ... }:
{
  name = "renamed";
  roles.only =
    { service, ... }:
    {
      environment.etc.named.text = "${name}, ${service.name} as ${service.config.name}";
    };
}
