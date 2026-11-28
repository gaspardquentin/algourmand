# syntax=docker/dockerfile:1
# One image for the api (FrankenPHP, classic mode), the queue worker and the scheduler.
# Targets: `dev` (dev dependencies, source bind-mounted) and `prod` (default, self-contained).

ARG FRANKENPHP_IMAGE=dunglas/frankenphp:1.14.0-php8.5.13-trixie
ARG COMPOSER_IMAGE=composer:2.11.3

FROM ${COMPOSER_IMAGE} AS composer-bin

# ---------------------------------------------------------------------------
# base: PHP extensions, unprivileged user, FrankenPHP config, entrypoint
# ---------------------------------------------------------------------------
FROM ${FRANKENPHP_IMAGE} AS base

WORKDIR /app

# OPcache is built into PHP 8.5: only its settings are added (docker/php/*.ini).
RUN install-php-extensions pdo_pgsql redis pcntl intl

ARG UID=1000
ARG GID=1000

# Port 8000 needs no privilege: drop the upstream bind capability so the binary also
# starts under no_new_privs / dropped capabilities (Kubernetes security contexts).
RUN setcap -r /usr/local/bin/frankenphp \
    && groupadd --non-unique --gid "${GID}" app \
    && useradd --non-unique --uid "${UID}" --gid "${GID}" --create-home --shell /bin/sh app \
    && chown -R app:app /config/caddy /data/caddy

COPY docker/frankenphp/Caddyfile /etc/frankenphp/Caddyfile
COPY docker/php/app.ini "${PHP_INI_DIR}/conf.d/zz-app.ini"
COPY --chmod=0755 docker/entrypoint.sh /usr/local/bin/docker-entrypoint

ENV SERVER_NAME=:8000

EXPOSE 8000

HEALTHCHECK --interval=10s --timeout=3s --start-period=20s --retries=3 \
    CMD curl -fsS -o /dev/null http://127.0.0.1:8000/up || exit 1

ENTRYPOINT ["docker-entrypoint"]
CMD ["frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile", "--adapter", "caddyfile"]

# ---------------------------------------------------------------------------
# tools: base + Composer (used by the vendor build and the dev image)
# ---------------------------------------------------------------------------
FROM base AS tools

RUN apt-get update \
    && apt-get install -y --no-install-recommends unzip \
    && rm -rf /var/lib/apt/lists/*

COPY --from=composer-bin /usr/bin/composer /usr/bin/composer

# ---------------------------------------------------------------------------
# vendor: production dependencies and optimized autoloader
# ---------------------------------------------------------------------------
FROM tools AS vendor

ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_CACHE_DIR=/tmp/composer-cache

COPY composer.json composer.lock ./

RUN --mount=type=cache,target=/tmp/composer-cache \
    composer install --no-dev --prefer-dist --no-scripts --no-autoloader --no-interaction --no-progress

COPY . .

RUN mkdir -p storage/app/private storage/app/public storage/framework/cache/data \
        storage/framework/sessions storage/framework/testing storage/framework/views \
        storage/logs bootstrap/cache \
    && composer dump-autoload --optimize --classmap-authoritative --no-dev --no-scripts --no-interaction \
    && php artisan package:discover --ansi \
    && composer check-platform-reqs --no-dev --no-interaction

# ---------------------------------------------------------------------------
# dev: dev dependencies installed in a volume, source bind-mounted on /app
# ---------------------------------------------------------------------------
FROM tools AS dev

# /config and /data are the image's XDG config and data dirs: Composer, PsySH (tinker)
# and Caddy all keep their state there, so the app user owns them in dev.
RUN cp "${PHP_INI_DIR}/php.ini-development" "${PHP_INI_DIR}/php.ini" \
    && mkdir -p /app/vendor /config/composer \
    && chown app:app /app /app/vendor \
    && chown -R app:app /config /data

COPY docker/php/opcache-dev.ini "${PHP_INI_DIR}/conf.d/zz-opcache.ini"

ENV OPTIMIZE_ON_START=false \
    COMPOSER_HOME=/config/composer

USER app

# ---------------------------------------------------------------------------
# prod (default target): no dev dependencies, read-only code, no .env
# ---------------------------------------------------------------------------
FROM base AS prod

RUN cp "${PHP_INI_DIR}/php.ini-production" "${PHP_INI_DIR}/php.ini"

COPY docker/php/opcache-prod.ini "${PHP_INI_DIR}/conf.d/zz-opcache.ini"

COPY --from=vendor /app /app

RUN chown -R app:app /app/storage /app/bootstrap/cache

ENV LOG_CHANNEL=stderr

USER app
