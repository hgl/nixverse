{
  channel = "master";
  deploy = {
    buildOnRemote = true;
    confirmTimeout = 300;
  };
  foo = {
    node0 = 1;
  };
}
