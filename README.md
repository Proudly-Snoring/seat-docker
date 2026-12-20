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
- The MariaDB client in the image does not use TLS (`skip-ssl`), as with the bookworm-based image. Trixie's client would otherwise require TLS, which the bundled `mariadb` service doesn't offer.

## Known limitations

SeAT 5 requires `laravel/framework` ^10.0. Laravel 10 is end-of-life, and every 10.x release has open security advisories. Composer blocks such packages by default, so the build turns blocking off (`policy.advisories.block=false`) and prints `composer audit` in the build log. Only an upstream SeAT release on a supported Laravel version can fix these advisories.

## Install

Run as root on the target host:

```text
bash <(curl -fsSL https://raw.githubusercontent.com/Proudly-Snoring/seat-docker/main/bootstrap.sh)
```

The script installs Docker if needed, then sets everything up in `/opt/seat-docker`. It generates `.env` with a random DB password and app key, asks for your domain and EVE application credentials, and starts:

```text
docker compose -f docker-compose.yml -f docker-compose.mariadb.yml -f docker-compose.proxy.yml up -d
```

SeAT then listens on `http://127.0.0.1:${PROXY_BACKEND_HTTP_PORT}` (default `8080`). Point your reverse proxy for `https://<SEAT_DOMAIN>` at that address.

The first start of `front` runs migrations and the SDE import, which can take several minutes. `worker` and `scheduler` wait until `front` is healthy.

## Compose files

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
docker build --build-arg SEAT_VERSION=5.0.2 -t seat:local .
```
