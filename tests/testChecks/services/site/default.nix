{ lib, name, ... }:
{
  options.label = lib.mkOption {
    type = lib.types.str;
    default = "label-${name}";
  };
  config.roles.web = ./web;
}
