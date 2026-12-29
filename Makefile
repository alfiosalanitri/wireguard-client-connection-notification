.DEFAULT_GOAL := help
.PHONY: help test lint check

SCRIPTS := wg-clients-guardian.sh install.sh

help: ## Show the available commands
	@awk -F ':.*## ' '/^[a-z-]+:.*## / { printf "  %-8s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

test: ## Run the test suite (requires bats and jq)
	bats tests

lint: ## Check the scripts (requires shellcheck)
	shellcheck --severity=warning $(SCRIPTS)

check: lint test ## Run lint and tests
