{ lib, writeText }:
(writeText "linuxTool" "").overrideAttrs { meta.platforms = lib.platforms.linux; }
