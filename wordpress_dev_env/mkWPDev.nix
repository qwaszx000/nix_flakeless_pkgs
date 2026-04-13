
{ lib, mkShellNoCC,
  formats, writeText,

  php, nginx, mariadb,
  libzip, libxml2, openssl, curl,
  
  projectPath, additionalPackages ? [],
  phpFpmExtraConf ? {},
  mariadbExtraConf ? {},
  
  nginxPort ? 8080,
  nginxName ? "localhost",
  nginxRoot ? "wordpress"
}:
let
  baseMutDir = projectPath + "/services";
  
  #Php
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
  };
  
  phpSockName = "php-fpm.socket";
  phpPidName = "php-fpm.pid";
  
  phpMutDir = baseMutDir + "/php-fpm";
  phpSockPath = "${phpMutDir}/${phpSockName}";
  phpPidPath = "${phpMutDir}/${phpPidName}";
  
  phpFpmConf = (formats.ini {}).generate "php-fpm.conf" ({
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
  } // phpFpmExtraConf);

  #MariaDB
  mariadbMutDir = baseMutDir + "/mariadb";
  mariadbPidPath = "${mariadbMutDir}/mariadb.pid";
  
  mariadbConf = (formats.ini {}).generate "my.cnf" ({
    mariadb = {
      basedir = mariadbMutDir;
      datadir = "data";
      
      general_log_file = "${mariadbMutDir}/mariadb.log";
      log_error = "${mariadbMutDir}/error.log";
      pid_file = mariadbPidPath;
      
      socket = "${mariadbMutDir}/mariadb.socket";
      
      bind_address = "127.0.0.1";
      port = 3306;
    };
  } // mariadbExtraConf);

  #Nginx
  nginxMutDir = baseMutDir + "/nginx";
  nginxConf = writeText "nginx.conf" ''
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
        root ${projectPath}/${nginxRoot};

        location / {
          index index.php;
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
    
    echo "Hello in nix-shell"
    echo "${phpFpmConf}"
    echo "${nginxConf}"
    echo "${mariadbConf}"

    echo "You can read logs and other mutable data in ${baseMutDir}"

    echo "Available commands:"
    echo "services_up/services_down"

    function services_up() {
      echo "services up"
      
      mariadbd-safe --defaults-file="${mariadbConf}" &
      php-fpm -p "${phpMutDir}" -y "${phpFpmConf}"
      nginx -p "${nginxMutDir}" -e error.log -c "${nginxConf}"
    }

    function services_down() {
      echo "services down"

      nginx -p "${nginxMutDir}" -e error.log -c "${nginxConf}" -s stop
      kill $(cat "${phpPidPath}")
      kill $(cat "${mariadbPidPath}")
    }
  '';
}
