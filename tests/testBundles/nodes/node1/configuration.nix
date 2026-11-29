{
  lib,
  bundles',
  ...
}:
{
  imports = [
    bundles'.sample.roles.client
  ];

  options.clientRoleValue = lib.mkOption {
    type = lib.types.str;
  };
}
