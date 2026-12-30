# blood_router: the contract is that of hero_router, the service has a name of its own
# The program is hrouter (server/ and bin/), the service keeps the name blood_router.
NAME     = hrouter
CONTRACT = hero_router
INTEGRATION_CMD = $(MAKE) --no-print-directory -C integration_tests

##@ blood_router
.PHONY: contract
contract: ## Copy the contract again from ../hero_router. Commit it by itself
	@rsync -a --delete ../hero_router/services/hero_router/ services/hero_router/
	@git status --short services

.PHONY: deployments
deployments: ## Make server/deployments.blood again from ../hero_lab
	@python3 scripts/deployments.py
