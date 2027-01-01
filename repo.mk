# blood_router: the contract is that of hero_router, the service has a name of its own
# The program is hrouter (server/ and bin/), the service keeps the name blood_router.
NAME     = hrouter
CONTRACT = hero_router
INTEGRATION_CMD = $(MAKE) --no-print-directory -C integration_tests

##@ blood_router
.PHONY: contract
contract: ## Copy the contract again from ../hero_router. Commit it by itself
	@# The domain mycelium and its screen say more here (traffic_get), and so does sessions (session_caller): compare these by hand.
	@# The domain ledgers is only here.
	@rsync -a --delete --exclude /oschemas/mycelium/ --exclude /oschemas/sessions/ --exclude /oschemas/ledgers/ --exclude /happs2/ledgers/ --exclude /happs2/router/views/mycelium.hview --exclude /happs2/router/views/contracts/hero_router.mycelium.json ../hero_router/services/hero_router/ services/hero_router/
	@git status --short services

# The contract of apps on a ledger, for lib/ledger_door.
.PHONY: ledger-contract ledger-gen
ledger-contract: ## Copy the contract of apps on a ledger again from ../blood_ledger
	@rsync -a --delete ../blood_ledger/services/on_ledger/oschemas/ lib/ledger_door/oschemas/
	@git status --short lib/ledger_door
ledger-gen: libs
	@$(MAKE) --no-print-directory -C $(OSCHEMA_REPO) generator >/dev/null
	@$(OSCHEMA) gen lib/ledger_door/oschemas on_ledger lib/ledger_door ledger_door >/dev/null && rm -f lib/ledger_door/app_live.blood lib/ledger_door/node_live.blood
gen: ledger-gen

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

# The library of Homebrew is made for the macOS of this machine, so the program is too.
ifeq ($(shell uname -s),Darwin)
export MACOSX_DEPLOYMENT_TARGET := $(shell sw_vers -productVersion | cut -d. -f1).0
endif

# macOS has no OpenSSL to build with. Only the static library is taken, so that the program also runs on a Mac without Homebrew.
.PHONY: openssl
openssl: libs ## macOS: put the OpenSSL 3 of Homebrew where the build finds it, for the router and for the library of the node
ifeq ($(shell uname -s),Darwin)
	@from=$$(brew --prefix openssl@3 2>/dev/null); [ -e "$$from/lib/libcrypto.a" ] || { echo "OpenSSL 3 is not there: brew install openssl@3" >&2; exit 1; }; \
	for to in server lib/mycelium_node lib/edge_seal; do to=$$to/openssl; \
	cmp -s "$$from/lib/libcrypto.a" $$to/lib/libcrypto.a || { rm -rf $$to && mkdir -p $$to/include $$to/lib && cp -RL "$$from/include/openssl" $$to/include/ && cp -L "$$from/lib/libcrypto.a" $$to/lib/; }; done
endif
gen: openssl

##@ Docs
HDOCS ?= $(BIN)/hdocs
.PHONY: docs-check docs-build
docs-check: ## Check the Blood Router manual ordering and structure
	@$(HDOCS) check docs/blood_router_manual
docs-build: ## Build the Blood Router manual (PDF and ebook)
	@$(HDOCS) build docs/blood_router_manual --strict
