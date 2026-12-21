![SeAT](https://i.imgur.com/aPPOxSK.png)

# seat-docker

A maintained fork of [eveseat/seat-docker](https://github.com/eveseat/seat-docker) that keeps the SeAT image rebuilt against current base images and dependencies.

Please report SeAT application issues to the main [SeAT repository](https://github.com/eveseat/seat). Report image or compose issues here.

## Differences from upstream

- The image is published as `ghcr.io/proudly-snoring/seat-docker` (multi-arch: amd64, arm64, arm/v7).
- The runtime image is based on `php:8.4-apache-trixie` and contains no compiler toolchain or `-dev` packages. PHP extensions are built in a separate stage.
- The `eveseat/seat` skeleton version is pinned (`SEAT_VERSION` build arg) instead of resolving `^5.0@dev`.
- Traefik is not shipped. SeAT is exposed on the host loopback, and you terminate TLS with your own reverse proxy.
- Compose healthchecks are defined, and services start in dependency order (`cache`/`mariadb` → `front` → `worker` → `scheduler`).
- `.env.example` defaults to `APP_ENV=production`.
- The bundled `mariadb` service runs MariaDB 11.8 (instead of 10.11). Trixie's MariaDB client requires TLS by default, and 11.8 provides it without configuration.

## Upgrading from MariaDB 10.11

The `mariadb` service sets `MARIADB_AUTO_UPGRADE=1`: on the first start with an existing 10.11 volume, it backs up the system tables and runs `mariadb-upgrade`. The upgrade is one-way, so dump your database before pulling the new compose files:

```text
docker compose exec mariadb sh -c 'mariadb-dump -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"' | gzip > seat_backup.sql.gz
```

## Known limitations

SeAT 5 requires `laravel/framework` ^10.0. Laravel 10 is end-of-life, and every 10.x release has open security advisories. Composer blocks such packages by default, so the build turns blocking off (`policy.advisories.block=false`) and prints `composer audit` in the build log. Only an upstream SeAT release on a supported Laravel version can fix these advisories.

## Install

Run as root on the target host:

```text
bash <(curl -fsSL https://raw.githubusercontent.com/Proudly-Snoring/seat-docker/main/bootstrap.sh)
```

The script installs Docker if needed, then sets everything up in `/opt/seat-docker`. It generates `.env` with a random DB password and app key, asks for your domain and EVE application credentials, and starts:

```text
docker compose up -d
```

SeAT then listens on `http://127.0.0.1:${PROXY_BACKEND_HTTP_PORT}` (default `8080`). Point your reverse proxy for `https://<SEAT_DOMAIN>` at that address.

The first start of `front` runs migrations and the SDE import, which can take several minutes. `worker` and `scheduler` wait until `front` is healthy.

## Compose files

`COMPOSE_FILE` in `.env` lists the files to load, so plain `docker compose` commands work from `/opt/seat-docker` (or the local folder where the files are located).
Default: all three below.

| File                         | Purpose                                                                                                |
| ---------------------------- | ------------------------------------------------------------------------------------------------------ |
| `docker-compose.yml`         | SeAT services (`front`, `worker`, `scheduler`) and Redis (`cache`)                                     |
| `docker-compose.mariadb.yml` | Bundled MariaDB. Omit it to use an external MySQL/MariaDB or PostgreSQL server (`DB_CONNECTION=pgsql`) |
| `docker-compose.proxy.yml`   | Publishes `front` on `127.0.0.1:${PROXY_BACKEND_HTTP_PORT}`                                            |

## Plugins

List the Composer packages in `SEAT_PLUGINS` (comma separated) in `.env`. Each container installs them at startup.

For plugin development, mount your sources under `packages/` and declare them in `packages/override.json`.

## Image tags

| Tag                           | Source                                 |
| ----------------------------- | -------------------------------------- |
| `5`, `5.x`, `5.x.y`, `latest` | git tags `5.x.y`                       |
| `edge`                        | `main` branch                          |
| `<branch>`                    | manual workflow runs on other branches |

## Building locally

```text
docker build -t seat:local .
docker build --build-arg SEAT_VERSION=5.0.2 --build-arg SEAT_DOCKER_VERSION=5.0.111 -t seat:local .
```

`SEAT_DOCKER_VERSION` is the image version shown in the SeAT footer (default `dev`). CI sets it from the git tag.
