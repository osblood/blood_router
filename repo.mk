# blood_router: the contract is that of hero_router, the service has a name of its own
# The program is hrouter (server/ and bin/), the service keeps the name blood_router.
NAME     = hrouter
CONTRACT = hero_router
INTEGRATION_CMD = $(MAKE) --no-print-directory -C integration_tests

##@ blood_router
.PHONY: contract
contract: ## Copy the contract again from ../hero_router. Commit it by itself
	@# The domain mycelium and its screen say more here (traffic_get): compare these by hand.
	@rsync -a --delete --exclude /oschemas/mycelium/ --exclude /happs2/router/views/mycelium.hview --exclude /happs2/router/views/contracts/hero_router.mycelium.json ../hero_router/services/hero_router/ services/hero_router/
	@git status --short services

.PHONY: deployments
deployments: ## Make server/deployments.blood again from ../hero_lab
	@python3 scripts/deployments.py
