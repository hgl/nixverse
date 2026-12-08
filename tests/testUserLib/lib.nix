{
  lib,
  my,
}:
{
  args = {
    lib = builtins.elem "x86_64-linux" lib.systems.flakeExposed;
    libP = {
      foo = my.lib.foo;
    };
    inputs = lib.attrNames my.inputs;
  };
  foo = "bar";
}
