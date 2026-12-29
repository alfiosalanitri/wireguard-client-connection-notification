.DEFAULT_GOAL := help
.PHONY: help test lint check docker-check e2e

SCRIPTS := wg-clients-guardian.sh install.sh $(wildcard docker/*.sh)

help: ## Show the available commands
	@awk -F ':.*## ' '/^[a-z0-9-]+:.*## / { printf "  %-13s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

test: ## Run the test suite (requires bats and jq)
	bats tests

lint: ## Check the scripts (requires shellcheck)
	shellcheck --severity=warning $(SCRIPTS)

check: lint test ## Run lint and tests

docker-check: ## Run lint and tests in a container (requires only docker)
	docker/lab.sh check

e2e: ## Test with a real WireGuard in Docker, SCENARIO="name..." to choose (default: all)
	docker/lab.sh test $(SCENARIO)
