
{ pkgs ? import <nixpkgs> {
  config.allowUnfree = true;
}}:
let
  pwd = builtins.getEnv "PWD";

  # utilsGit = builtins.fetchGit {
  #   url = "https://github.com/qwaszx000/nix_flakeless_pkgs";
  #   ref = "master";
  #   rev = "05ceea4e77c20aa3a9f6a30ebaa716ca3195072e";
  # };
  # utils = import utilsGit;
  
  utils = import ../../default.nix;
  inherit (utils) mkWPDev;

in pkgs.callPackage mkWPDev {

  #You can use php.withExtensions to add extensions
  php = pkgs.php83.withExtensions ({ all, enabled }:
      enabled ++ [all.xdebug]);

  phpIniExtraConf = ''
    xdebug.mode=debug
    xdebug.client_discovery_header=HTTP_X_HELLO_ME
  '';

  additionalPackages = with pkgs; [
    intelephense
  ];

  # Without leading slash
  projectPath = pwd;

  phpFpmExtraConf = {
    www = {
      pm = "dynamic";
      "pm.max_children" = 3;
      "pm.min_spare_servers" = 1;
      "pm.max_spare_servers" = 2;
    };
  };

  mariadbAddr = "127.0.0.1";
  mariadbPort = 3307;
  mariadbExtraConf = {
    mariadb = {
      #SHOW ENGINES;
      # MEMORY becomes default
      # default_storage_engine = "MEMORY";
    };
  };

  nginxPort = 8081;
  nginxName = "127.0.0.1";
  nginxRoot = "wordpress_root";
  nginxConfigure = ({nginx, nginxPort, nginxName, nginxRootPath, phpSockPath}: ''
        error_log error.log;
        pid nginx.pid2;

        events {
            worker_connections  1024;
        }

        http {
          include ${nginx}/conf/mime.types;
          default_type  application/octet-stream;

          access_log off;

          keepalive_timeout 65;
          gzip on;

          server {
            listen ${toString nginxPort};
            server_name ${nginxName};
            root ${nginxRootPath};
            index index.php;

            location / {
              try_files $uri $uri/ /index.php?$args;
            }

            location ~ \.php$ {
              fastcgi_pass   unix:${phpSockPath};
              fastcgi_index  index.php;
              fastcgi_param  SCRIPT_FILENAME  $document_root$fastcgi_script_name;
              include        ${nginx}/conf/fastcgi_params;
            }
          }
        }
  '');

  shellHookExtra = ({nginxPort}: ''
    echo "Hello with port: ${toString nginxPort}"
  '');
}
