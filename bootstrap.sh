#!/bin/bash

# This script attempts to bootstrap an environment, ready to
# use as a docker installation for SeAT.

# 2018 - 2023 @leonjza

set -e

SEAT_DOCKER_INSTALL=/opt/seat-docker
SEAT_GITHUB_REPO=Proudly-Snoring/seat-docker
SEAT_GITHUB_BRANCH=main
SEAT_RAW_URL=https://raw.githubusercontent.com/$SEAT_GITHUB_REPO/$SEAT_GITHUB_BRANCH

echo "SeAT Docker Bootstrap"
echo
echo "This script will install docker, docker-compose, download"
echo "all of the nessesary container and finally start up a fresh"
echo "SeAT installation."
echo
echo "Everything will live in $SEAT_DOCKER_INSTALL"

read -p "Are you sure you want to continue? [Y/n] " -n 1 -r
echo    # (optional) move to a new line
if [[ ! $REPLY =~ ^[Yy]$ ]]
then
    echo "Please type \"y\" to continue"
    exit 1
fi

# Running as root?
if (( $EUID != 0 )); then

    echo "Please run as root"
    exit
fi

# Have curl?
if ! [ -x "$(command -v curl)" ]; then

    echo "curl is not installed."
    exit 1
fi

# Have docker?
if ! [ -x "$(command -v docker)" ]; then

    echo "Docker is not installed. Installing..."

    sh <(curl -fsSL get.docker.com)

    echo "Docker installed"
fi

# Make sure /opt/seat-docker exists
echo "Ensuring $SEAT_DOCKER_INSTALL is available..."
mkdir -p $SEAT_DOCKER_INSTALL
cd $SEAT_DOCKER_INSTALL

echo    # (optional) move to a new line
echo "Grabbing docker-compose and .env file"
curl -fsSL $SEAT_RAW_URL/docker-compose.yml -o $SEAT_DOCKER_INSTALL/docker-compose.yml
curl -fsSL $SEAT_RAW_URL/docker-compose.mariadb.yml -o $SEAT_DOCKER_INSTALL/docker-compose.mariadb.yml
curl -fsSL $SEAT_RAW_URL/docker-compose.proxy.yml -o $SEAT_DOCKER_INSTALL/docker-compose.proxy.yml
curl -fsSL $SEAT_RAW_URL/.env.example -o $SEAT_DOCKER_INSTALL/.env

echo "Generating a random database password and writing it to the .env file."
sed -i -- 's/DB_PASSWORD=i_should_be_changed/DB_PASSWORD='$(head /dev/urandom | tr -dc A-Za-z0-9 | head -c22 ; echo '')'/g' .env
echo "Generating an application key and writing it to the .env file."
sed -i -- 's/APP_KEY=insecure/APP_KEY='$(head /dev/urandom | tr -dc A-Za-z0-9 | head -c32 ; echo '')'/g' .env

echo    # (optional) move to a new line
echo "Setup the domain"
while true; do
  while [ -z "$SEAT_DOMAIN" ]
  do
    read -p "SeAT domain (eg: seat.domain.tld): " SEAT_DOMAIN
  done

  read -p "SeAT will be served over https://${SEAT_DOMAIN} - is that correct ? [Y/n]" -n 1 -r
  echo    # (optional) move to a new line
  case $REPLY in
    [yY]|"") sed -i -- 's/SEAT_DOMAIN=seat.domain.tld/SEAT_DOMAIN='"${SEAT_DOMAIN}"'/g' .env
      break ;;
    *) SEAT_DOMAIN=''
       echo "No changes have been applied. Please provide the domain on which SeAT will be served"
  esac
done

echo    # (optional) move to a new line
echo "Setup EVE Online Application"
echo "Please go to https://developers.eveonline.com/applications/create in order to create a new application"
echo "You must use https://${SEAT_DOMAIN}/auth/eve/callback as callback"

while [ -z "$CLIENT_ID" ]
do
  read -p "Client ID: " CLIENT_ID
done

while [ -z "$CLIENT_SECRET" ]
do
  read -p "Secret Key: " CLIENT_SECRET
done

sed -i -- 's/EVE_CLIENT_ID=null/EVE_CLIENT_ID='"${CLIENT_ID}"'/g' .env
sed -i -- 's/EVE_CLIENT_SECRET=null/EVE_CLIENT_SECRET='"${CLIENT_SECRET}"'/g' .env

echo    # (optional) move to a new line
echo "Starting docker stack. This will download the images too. Please wait..."
docker compose -f docker-compose.yml -f docker-compose.mariadb.yml -f docker-compose.proxy.yml up -d

PROXY_PORT=$(grep -E '^PROXY_BACKEND_HTTP_PORT=' .env | cut -d= -f2)

echo    # (optional) move to a new line
echo "Done! The containers are now initialising. To check what is happening, run 'docker compose logs --tail 5 -f' in ${SEAT_DOCKER_INSTALL}"
echo "SeAT listens on http://127.0.0.1:${PROXY_PORT:-8080} - point your TLS reverse proxy for https://${SEAT_DOMAIN} at it."
