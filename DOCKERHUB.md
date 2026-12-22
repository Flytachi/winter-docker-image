# Flytachi Winter

| [![publish](https://github.com/Flytachi/winter-docker-image/actions/workflows/publish.yml/badge.svg)](https://github.com/Flytachi/winter-docker-image/actions/workflows/publish.yml) | [![Based on phpswoole/swoole](https://img.shields.io/badge/based%20on-phpswoole%2Fswoole-2496ED?logo=docker&logoColor=white)](https://hub.docker.com/r/phpswoole/swoole) | [![Winter](https://img.shields.io/badge/Winter-winterframe.net-4FC3F7)](https://winterframe.net) | [![GitHub](https://img.shields.io/badge/GitHub-winter--docker--image-181717?logo=github)](https://github.com/Flytachi/winter-docker-image) |
| :---: | :---: | :---: | :---: |

**Last updated:** {{updated}} — the images are rebuilt every Monday with the base image's security fixes.

The runtime image for [Winter](https://winterframe.net) applications: Swoole and the PHP extensions the framework and its packages use, a non-root user, and an entrypoint that starts the application as PID 1.

- **Winter** — [winterframe.net](https://winterframe.net), the kernel: [github.com/Flytachi/winter-kernel](https://github.com/Flytachi/winter-kernel)
- **Source of this image** — [github.com/Flytachi/winter-docker-image](https://github.com/Flytachi/winter-docker-image)
- **Base image** — [phpswoole/swoole](https://hub.docker.com/r/phpswoole/swoole)

## What is inside

| In the image | Not in the image |
| --- | --- |
| PHP + Swoole (`phpswoole/swoole:<swoole>-php<version>-alpine`, an exact Swoole release) | your code |
| `pcntl`, `bcmath`, `pdo_pgsql` + `pgsql`, `pdo_mysql`, `redis`, opcache | `vendor/` with winter-kernel |
| user `winter` (uid 1000) — everything runs as it, `procps` | `.env` |
| `bash` with tab completion for `./call` | |
| opcache settings for production, `memory_limit = 256M` | |

Platforms: `linux/amd64`, `linux/arm64`. The entrypoint runs `call application start` — it needs a winter-kernel that has it.

## Tags

| Tag | Moves? |
| --- | --- |
| `latest` | the main build of the newest PHP |
| `8.5` | the main build of PHP 8.5 |
| `8.5-swoole6.3` | the newest 6.3.x built for PHP 8.5 |
| `8.5-swoole6.3.2` | that exact build |
| `8.5-swoole6.3-20261222` | never — **pin this in production**. The newest 8 of each line are kept |
| `8.5-rc`, `8.5-swoole6.4.0-rc` | a build being tried before it is released — not for production |

Every tag there is: the **Tags** tab. Which versions are built is decided in [versions.json](https://github.com/Flytachi/winter-docker-image/blob/main/versions.json). Rebuilt every Monday, so the base image's security fixes reach the published images.

## Using it

```dockerfile
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --optimize-autoloader --ignore-platform-reqs

FROM flytachi/winter:8.5
COPY --from=vendor --chown=winter:winter /app/vendor ./vendor
COPY --chown=winter:winter . .

# Starts the application as PID 1: `call application start` (`… dev` with DEV=true),
# after `call di build` in production. Inherited from the image — repeated to be seen.
ENTRYPOINT ["winter-entrypoint"]
```

`--chown=winter:winter` matters: the image runs as `winter`, not root, so the application writes its `.winter/` folder (and logs) only into files that are `winter`'s.

```bash
docker compose up             # production: opcache on, `call di build` before the start
DEV=true docker compose up    # development: opcache off, hot reload
docker run --rm flytachi/winter:8.5 php -m    # any command runs instead of the application
```

## How it starts

| Situation | What runs |
| --- | --- |
| a command is given — `docker run … php -m` | that command, instead of the application |
| no `/app/call` | nothing: it says the project is missing and exits 1 |
| `DEV=true` | opcache off, then `call application start dev` — hot reload |
| otherwise | opcache on, `call di build`, then `call application start` |

Everything runs as `winter` (uid 1000), never root — the application and every console opened into the container (`docker exec`, Portainer, `kubectl exec`). Root, when really needed: `docker exec -u root …`. The uid is a number, so Kubernetes' `runAsNonRoot` accepts it.

The application is PID 1: `docker stop` sends it SIGTERM, and it stops every component cleanly before it exits.

## Your own PHP settings

PHP reads `/usr/local/etc/php/conf.d/` in alphabetical order, a later file overriding an earlier one:

```dockerfile
FROM flytachi/winter:8.5
COPY docker/php-memory.ini /usr/local/etc/php/conf.d/20-memory.ini
COPY docker/php-opcache.ini /usr/local/etc/php/conf.d/10-opcache.ini
```

A replaced opcache file keeps these two lines, or development runs with opcache on:

```ini
opcache.enable=${WINTER_OPCACHE}
opcache.enable_cli=${WINTER_OPCACHE}
```

The HTTP workers' memory needs no image change: `SERVER_MEMORY_LIMIT=512M` in the environment sets it per worker. An extension the image lacks is added in the project's Dockerfile, as in [extensions/](https://github.com/Flytachi/winter-docker-image/tree/main/extensions).
