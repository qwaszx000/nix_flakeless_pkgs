
{ lib, mkShellNoCC,
  formats, writeText,

  php, nginx, mariadb,
  libzip, libxml2, openssl, curl,
  
  projectPath, additionalPackages ? [],
  
  phpFpmExtraConf ? {},
  phpIniExtraConf ? "",
  
  mariadbExtraConf ? {},
  mariadbAddr ? "127.0.0.1",
  mariadbPort ? 3306,
  
  nginxPort ? 8080,
  nginxName ? "localhost",
  nginxRoot ? "wordpress",
  nginxConfigure ? null,

  shellHookExtra ? null
}:
let
  callbacksData = {
    inherit projectPath baseMutDir
      phpMutDir phpSockPath phpPidPath
      
      mariadb mariadbMutDir mariadbPidPath mariadbSockPath
      mariadbAddr mariadbPort
      
      nginx nginxMutDir nginxPort nginxName nginxRootPath;

    php = phpP;
  };
  baseMutDir = projectPath + "/services";
  
  #Php
  phpIniConf = "";
  phpP = php.buildEnv {
    extensions = ({ all, enabled }:
      enabled
      ++ (with all; [
        all.mysqli
        all.curl
        all.dom
        all.exif
        all.fileinfo
        all.igbinary
        all.imagick
        all.mbstring
        all.xml
        all.zip
        all.apcu
      ])
    );
    extraConfig = lib.strings.concatStringsSep "\n" [phpIniConf phpIniExtraConf];
  };
  
  phpSockName = "php-fpm.socket";
  phpPidName = "php-fpm.pid";
  
  phpMutDir = baseMutDir + "/php-fpm";
  phpSockPath = "${phpMutDir}/${phpSockName}";
  phpPidPath = "${phpMutDir}/${phpPidName}";
  
  phpFpmConf = (formats.ini {}).generate "php-fpm.conf"
    (lib.attrsets.recursiveUpdate {
      global = {
        pid = phpPidPath;
        error_log = phpMutDir + "/error_log";
        log_level = "notice";
      };

      www = {
        prefix = phpMutDir;
        listen = phpSockName;

        pm = "static";
        "pm.max_children" = 1;
      };
    } phpFpmExtraConf);

  #MariaDB
  mariadbMutDir = baseMutDir + "/mariadb";
  mariadbPidPath = "${mariadbMutDir}/mariadb.pid";
  mariadbSockPath = "${mariadbMutDir}/mariadb.socket";
  
  mariadbConf = (formats.ini {}).generate "my.cnf"
    (lib.attrsets.recursiveUpdate {
      mariadb = {
        basedir = mariadbMutDir;
        datadir = "data";
      
        general_log_file = "${mariadbMutDir}/mariadb.log";
        log_error = "${mariadbMutDir}/error.log";
        pid_file = mariadbPidPath;
      
        socket = mariadbSockPath;
      
        bind_address = mariadbAddr;
        port = mariadbPort;
      };
    } mariadbExtraConf);

  #Nginx
  nginxMutDir = baseMutDir + "/nginx";
  nginxRootPath = "${projectPath}/${nginxRoot}";

  nginxDefaultConf = ''
        error_log error.log;
        pid nginx.pid;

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
  '';
  nginxConf = writeText "nginx.conf" (
    if builtins.isFunction nginxConfigure
      then lib.callPackageWith callbacksData nginxConfigure {}
      else nginxDefaultConf);
in
mkShellNoCC {
  inputsFrom = [
    phpFpmConf
    mariadbConf
    nginxConf

    libzip
    libxml2
    openssl
    (lib.getLib curl)
  ];
  
  packages = [
    phpP

    nginx
    mariadb
  ] ++ additionalPackages;

  shellHook = ''
    if [ ! -d "${phpMutDir}" ]; then
      echo "Creating php service dir..."
      mkdir -p "${phpMutDir}"
    fi

    if [ ! -d "${mariadbMutDir}" ]; then
      echo "Creating mariadb service dir..."
      mkdir -p "${mariadbMutDir}"
      mariadb-install-db --datadir="${mariadbMutDir}/data" --auth-root-authentication-method=normal
    fi

    if [ ! -d "${nginxMutDir}" ]; then
      echo "Creating nginx service dir..."
      mkdir -p "${nginxMutDir}"
    fi

    # Stop services on exit from nix-shell
    trap services_down EXIT
    
    echo "Services configs:"
    echo "php.ini: ${phpP.phpIni}"
    echo "php-fpm: ${phpFpmConf}"
    echo "nginx: ${nginxConf}"
    echo "mariadb: ${mariadbConf}"
    echo ""

    echo "You can read logs and other mutable data in ${baseMutDir}"
    echo 'Use "mariadb -u root -S ${mariadbSockPath}" to connect to mariadb'
    echo 'Mariadb will listen on ${mariadbAddr}:${toString mariadbPort}'
    echo 'nginx on ${nginxName}:${toString nginxPort}'
    echo ""

    echo "Available commands:"
    echo "(services|mariadb|phpfpm|nginx)_(up|down)"

    #Up
    function services_up() {
      echo "services up"

      mariadb_up
      phpfpm_up
      nginx_up
    }

    function nginx_up() {
      nginx -p "${nginxMutDir}" -e error.log -c "${nginxConf}" >"${nginxMutDir}"/start.logs 2>&1
    }

    function mariadb_up() {
      mariadbd-safe --defaults-file="${mariadbConf}" >"${mariadbMutDir}"/start.logs 2>&1 &
    }

    function phpfpm_up() {
      php-fpm -p "${phpMutDir}" -y "${phpFpmConf}" >"${phpMutDir}"/start.logs 2>&1
    }

    #Down
    function services_down() {
      echo "services down"

      nginx_down
      phpfpm_down
      mariadb_down
    }

    function nginx_down() {
      nginx -p "${nginxMutDir}" -e error.log -c "${nginxConf}" -s stop >>"${nginxMutDir}"/start.logs 2>&1
    }

    function mariadb_down() {
      kill $(cat "${mariadbPidPath}" 2>/dev/null) 2>/dev/null
    }

    function phpfpm_down() {
      kill $(cat "${phpPidPath}" 2>/dev/null) 2>/dev/null
    }
    
  '' + (if builtins.isFunction shellHookExtra
    then lib.callPackageWith callbacksData shellHookExtra {}
    else "");
}
