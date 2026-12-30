# The Blood router as a real service: hero_proc runs it under a name of its own, with a new database for each run,
# and steps.sh asks it everything over its socket. `make clean` takes the service and its data away.
SHELL := /usr/bin/env bash -eu -o pipefail
BIN := $(abspath ../target)/hrouter
SERVICE := test_hero_router_blood
DATA := $(HOME)/hero/var/$(SERVICE)
SOCKET := $(HOME)/hero/var/sockets/local/$(SERVICE)/rpc_bin.sock
# Its TCP port: the first free one from here.
PORT := 19988
NR := $(shell date +%Y%m%d_%H%M%S)
FILE := $(DATA)/$(NR)_integration.sqlite

.PHONY: all build run start steps signing network drops restart compare compare_answers compare_mcp compare_flows compare_pages compare_repos live stop logs clean
all: ## build, start, every step, stop
	@$(MAKE) --no-print-directory build
	@$(MAKE) --no-print-directory run

build:
	@$(MAKE) --no-print-directory -C .. release

run: ## start, every step, stop
	@trap '$(MAKE) -s stop' EXIT; $(MAKE) -s start NR=$(NR); $(MAKE) -s steps

start: ## put the server under hero_proc and wait until it answers
	@mkdir -p $(DATA)
	hero_proc -q service add $(SERVICE) --description "test of blood_router: make -C integration_tests clean"
	hero_proc -q service add-job $(SERVICE) server --exec "exec env HROUTER_PORT=$(PORT) HROUTER_NODE=test_near HROUTER_NODE_KEY=$(DATA)/mycelium/priv_key.bin $(BIN) --server $(SERVICE) $(FILE)" --restart on-failure --restart-delay 100
	hero_proc -q service start $(SERVICE)
	for i in $$(seq 100); do [ -S $(SOCKET) ] && break; sleep 0.05; done
	[ -S $(SOCKET) ] || { hero_proc service logs $(SERVICE) -n 30; exit 1; }

steps: ## every step, against the server that `start` started
	@./steps.sh $(BIN) $(SERVICE)

restart: ## its own restart: not together with other tests
	@./restart.sh $(BIN) $(SERVICE)

signing: ## the signing keys: made, approved, used, checked by hero_router and by gpg, and taken away
	@./signing.sh $(BIN) $(SERVICE)

network: ## calls, pages and streams between this one, itself and hero_router in Rust, with a node of the network for each
	@./nodes.sh start $(BIN)
	@trap './nodes.sh stop' EXIT; ./network.sh $(BIN) $(SERVICE) $(SERVICE)_far

drops: ## drops and pools: here, and together with a second router over the network
	@./nodes.sh start $(BIN)
	@trap './nodes.sh stop' EXIT; ./drops.sh $(BIN) $(SERVICE) $(SERVICE)_far

compare: ## the same questions to hero_router in Rust and to the server that `start` started
	@$(MAKE) -s -j4 compare_answers compare_mcp compare_flows compare_pages
	@$(MAKE) -s compare_repos

compare_answers:
	@BIN=$(BIN) OURS=$(SERVICE) ../compatibility_test/run.sh
compare_mcp:
	@BIN=$(BIN) OURS=$(SERVICE) ../compatibility_test/mcp.sh
compare_flows:
	@../compatibility_test/flows.sh $(SERVICE)
compare_pages:
	@OURS=$(SERVICE) ../compatibility_test/door.sh

compare_repos: ## what the checkouts declare: with the last reading of hero_router, which may be of an older checkout
	@OURS=$(SERVICE) ../compatibility_test/repos.sh

live: ## in the place of hero_router for some seconds: keys and other Heroes are away then. First: start
	@./live.sh

stop: ## stop it
	@hero_proc -q service stop $(SERVICE)

logs: ## what it printed
	@hero_proc service logs $(SERVICE) -n 50

clean: stop ## take it out of hero_proc, with its databases
	hero_proc -q service remove $(SERVICE)
	-for s in test_directory_nap test_router_mycelium test_router_mycelium_far $(SERVICE)_far; do hero_proc -q service remove $$s; done
	rm -f $(HOME)/hero/var/test_hero_router_blood/*_integration*.sqlite*
