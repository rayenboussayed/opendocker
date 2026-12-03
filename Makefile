DOCKER := docker
BUILD_FLAGS ?=
# BUILD_FLAGS ?= --pull --no-cache

COMPOSE_OPENCODE := -f docker-compose.opencode.yml
COMPOSE_N8N      := -f docker-compose.n8n.yml
COMPOSE_ALL      := $(COMPOSE_OPENCODE) $(COMPOSE_N8N)
COMPOSE          ?= $(COMPOSE_ALL)

# Optional gitignored local overrides, applied last (win over core); `CUSTOM_COMPOSE=` disables
CUSTOM_COMPOSE := $(wildcard docker-compose.custom.yml)

# Recursive (=) so target-specific COMPOSE values are picked up
DC = $(DOCKER) compose $(COMPOSE) $(addprefix -f ,$(CUSTOM_COMPOSE))
UP = @trap : INT TERM; $(DC) up; $(MAKE) --no-print-directory $(1) COMPOSE="$(COMPOSE)" CUSTOM_COMPOSE="$(CUSTOM_COMPOSE)"

.DEFAULT_GOAL := run
.PHONY: run run-clean run-opencode run-opencode-clean run-n8n run-n8n-clean pull build down clean

# Per-stack compose selection (also applies to prerequisites like `pull` and `build`)
run-opencode run-opencode-clean: COMPOSE := $(COMPOSE_OPENCODE)
run-n8n run-n8n-clean:           COMPOSE := $(COMPOSE_N8N)

# Latest source and images, scoped to the selected stack by its target-specific COMPOSE
pull:
	git pull --ff-only
	$(DC) pull

run run-opencode run-n8n: pull
	$(call UP,down)

run-clean run-opencode-clean run-n8n-clean: pull build
	$(call UP,clean)

build:
	$(DC) build $(BUILD_FLAGS)

down:
	$(DC) down --remove-orphans

clean:
	$(DC) down --rmi local --remove-orphans