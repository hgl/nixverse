{ modules', bundles', ... }:
{
  imports = [
    modules'.used
    bundles'.sample.modules.bundleModule
  ];
}
