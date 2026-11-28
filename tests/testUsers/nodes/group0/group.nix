{
  common =
    { lib, ... }:
    {
      system = "x86_64-linux";
      channel = "unstable";
      users.main.name = lib.mkDefault "alice";
    };
  node1 = {
    users.main.name = "bob";
  };
  node2 = { };
  node3 = {
    users.main.enable = false;
  };
  node4 = {
    users.other.name = "alice";
  };
}
