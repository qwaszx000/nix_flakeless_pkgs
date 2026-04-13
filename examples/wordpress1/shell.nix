
{ pkgs ? import <nixpkgs> {
  config.allowUnfree = true;
}}:
let
  pwd = builtins.getEnv "PWD";
  utils = import ../../default.nix;
  inherit (utils) mkWPDev;
in pkgs.callPackage mkWPDev {

  #You can use php.buildEnv to add extensions and php.ini config values
  php = pkgs.php83;
  additionalPackages = with pkgs; [
    intelephense
  ];

  # Without leading slash
  projectPath = pwd;

  nginxPort = 8081;
}
