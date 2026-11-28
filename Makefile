.DEFAULT_GOAL := help
.PHONY: help up down build install setup migrate fresh restart-worker shell artisan composer test pint analyse logs ps

# Build the dev image with the host user's ids so bind-mounted files stay owned by you.
export HOST_UID ?= $(shell id -u)
export HOST_GID ?= $(shell id -g)

MAKEFLAGS += --no-print-directory

COMPOSE := docker compose
# Allocate a TTY only when make runs in a terminal.
TTY := $(shell [ -t 0 ] || echo -T)
EXEC := $(COMPOSE) exec $(TTY) app
RUN := $(COMPOSE) run --rm --no-deps $(TTY) app

help: ## List the available targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# vendor/ is created up front: Docker would otherwise create the mount point of the vendor
# volume as root on the host.
up: ## Start the stack in the background and wait until it is healthy
	@mkdir -p vendor
	$(COMPOSE) up -d --wait

down: ## Stop the stack (volumes are kept)
	$(COMPOSE) down

build: ## Build the dev image
	$(COMPOSE) build

install: ## Install the Composer dependencies inside the container
	@mkdir -p vendor
	$(RUN) composer install --no-interaction

setup: ## First run: .env, image, dependencies, app key, stack, migrations
	@test -f .env || cp .env.example .env
	@grep -Eq '^DB_CONNECTION=pgsql' .env || { \
		echo ".env predates the Docker stack: merge the DB_*, CACHE_STORE, QUEUE_CONNECTION, REDIS_HOST," >&2; \
		echo "MAIL_* and LOG_CHANNEL values from .env.example (or move .env aside), then rerun make setup." >&2; \
		exit 1; }
	$(MAKE) build
	$(MAKE) install
	@grep -Eq '^APP_KEY=.+' .env || $(RUN) php artisan key:generate --no-interaction
	$(MAKE) up
	$(MAKE) migrate

migrate: ## Run the database migrations
	$(EXEC) php artisan migrate --force

fresh: ## Drop every table, migrate and seed
	$(EXEC) php artisan migrate:fresh --seed --force

restart-worker: ## Restart the queue worker so it picks up code changes
	$(COMPOSE) restart worker

shell: ## Open a shell in the app container
	$(EXEC) sh

artisan: ## Run an Artisan command: make artisan c="route:list"
	$(EXEC) php artisan $(c)

composer: ## Run a Composer command: make composer c="require vendor/package"
	$(RUN) composer $(c)

test: ## Run the test suite (SQLite in memory, see phpunit.xml)
	$(RUN) composer test

pint: ## Fix the code style with Pint
	$(RUN) vendor/bin/pint

analyse: ## Run Larastan
	$(RUN) composer analyse

logs: ## Follow the logs of every service
	$(COMPOSE) logs -f --tail=100

ps: ## Show the services and their health
	$(COMPOSE) ps
