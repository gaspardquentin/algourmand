# Algourmand API

REST JSON API behind the Algourmand iOS app: accounts, nutrition profile, weekly preferences, recipe catalog and weekly meal-plan generation. It is a single Laravel application (layered monolith) served under `/api/v1`.

## Stack

- PHP 8.5, Laravel 13, Laravel Sanctum (Bearer personal access tokens)
- PostgreSQL 17 and Redis 7 (cache, queue, rate limiting); SQLite in memory for the test suite
- FrankenPHP (classic mode) in Docker: one image for the API, the queue worker and the scheduler
- `dedoc/scramble` for the OpenAPI documentation, `promphp/prometheus_client_php` for metrics (endpoint to come)
- Pint, Larastan and PHPUnit for quality

## Local setup (Docker Compose)

Requirements: Docker with the Compose plugin, and `make`.

```bash
make setup    # first run: .env from .env.example, image, composer install, app key, stack, migrations
make up       # later runs: start the stack
make help     # every shortcut (migrate, fresh, shell, artisan, composer, test, pint, analyse, logs, ps)
```

| Service | Role | URL |
| --- | --- | --- |
| `app` | API (FrankenPHP) | http://localhost:8000 (`/up` health check, `/api/v1/...`) |
| `worker` | `queue:work` on Redis | - |
| `scheduler` | `schedule:work` | - |
| `postgres` | PostgreSQL 17 | internal only |
| `redis` | Redis 7 | internal only |
| `mailpit` | catches outgoing mail | http://localhost:8025 |

Coming from a pre-Docker checkout, `make setup` stops if `.env` does not use `DB_CONNECTION=pgsql`: merge the `DB_*`, `CACHE_STORE`, `QUEUE_CONNECTION`, `REDIS_HOST`, `MAIL_*` and `LOG_CHANNEL` values from `.env.example` into it (or move it aside) and run it again.

The source is bind-mounted into the containers, so code changes are live for the API and the scheduler; the queue worker keeps the code it booted with, so run `make restart-worker` after changing a job or anything it uses. Dependencies live in a Docker volume (`make install` after a `composer.lock` change), separate from any host `vendor/`. Containers run with your user id, so generated files stay yours. Host ports can be changed with `APP_PORT` and `MAILPIT_PORT` in `.env`. Migrations never run on container start: use `make migrate`.

Artisan and Composer go through the containers: `make artisan c="route:list"`, `make composer c="show --direct"`.

### Without Docker

Install PHP 8.5 with `pdo_sqlite`, `mbstring`, `intl` and `bcmath` (plus `pdo_pgsql` and `redis` to use PostgreSQL and Redis) and Composer 2, then switch these `.env` values before running `composer setup`:

```dotenv
DB_CONNECTION=sqlite      # and remove or comment the other DB_* keys
CACHE_STORE=database      # or array
QUEUE_CONNECTION=database # or sync
MAIL_MAILER=log
```

Serve the API with `php artisan serve` (http://localhost:8000).

Project settings live in `config/algourmand.php` and are driven by the `.env` keys documented in `.env.example`. The API documentation is served at `/docs/api` (OpenAPI spec at `/docs/api.json`); they are disabled in production unless `API_DOCS_ENABLED=true`.

## Quality checks

```bash
make test       # PHPUnit (composer test without Docker)
make pint       # Pint (composer lint)
make analyse    # Larastan, PHPStan level 8 (composer analyse)
```

Run `vendor/bin/pint --dirty` before every commit.

## API conventions

- All routes are prefixed with `/api/v1`; protected routes use `Authorization: Bearer <token>`.
- JSON keys are `snake_case`, ids are UUIDs, dates are ISO-8601 UTC.
- Single resources are returned unwrapped; errors are `{ "message": "...", "errors": { ... } }`.
- The locale is negotiated from the `Accept-Language` header (`en` or `fr`, `en` by default); translations arrive with later slices.

The full conventions are in [`docs/architecture.md`](docs/architecture.md) and the delivery plan in [`docs/roadmap.md`](docs/roadmap.md).

## Git workflow

- Feature branches are created from `dev` and merged back into `dev` through pull requests.
- `main` only receives releases.
- Commits follow Conventional Commits (`feat(scope): ...`, `fix(scope): ...`, `chore: ...`).
