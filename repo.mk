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

.PHONY: rehearse take-over give-back
rehearse: release ## The takeover of hero_router's store on a copy, under a test name: do both say the same?
	@scripts/rehearse.sh
take-over: release ## Put it in the place of hero_router on this account, with what is stored; or a new version of it
	@scripts/take_over.sh
give-back: ## Put the kept hero_router in Rust back
	@scripts/give_back.sh
