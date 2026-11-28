#!/bin/sh
# Shared entrypoint of the api, worker and scheduler containers.
# It never runs migrations: run `php artisan migrate --force` as a one-off task.
set -eu

if [ "${1:-}" != "composer" ]; then
    if [ ! -f vendor/autoload.php ]; then
        echo "vendor/autoload.php is missing: run 'make install' to install the dependencies." >&2
        exit 1
    fi

    if [ "${OPTIMIZE_ON_START:-true}" = "true" ] && [ "${APP_ENV:-production}" != "local" ]; then
        # Outside dev the key comes from a real environment variable, never from a .env file.
        : "${APP_KEY:?APP_KEY must be set}"
        # The application has no Blade views of its own, so view caching is skipped.
        php artisan optimize --except=views --no-interaction
    fi
fi

exec "$@"
