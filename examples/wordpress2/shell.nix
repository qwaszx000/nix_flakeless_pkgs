
{ pkgs ? import <nixpkgs> {
  config.allowUnfree = true;
}}:
let
  pwd = builtins.getEnv "PWD";
  utilsGit = builtins.fetchGit {
    url = "https://github.com/qwaszx000/nix_flakeless_pkgs";
    ref = "master";
    rev = "05ceea4e77c20aa3a9f6a30ebaa716ca3195072e";
  };
  utils = import utilsGit;
  inherit (utils) mkWPDev;
in pkgs.callPackage mkWPDev {

  #You can use php.buildEnv to add extensions and php.ini config values
  php = pkgs.php83;
  additionalPackages = with pkgs; [
    intelephense
  ];

  # Without leading slash
  projectPath = pwd;

  nginxPort = 8080;
}
