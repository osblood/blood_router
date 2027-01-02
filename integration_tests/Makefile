# The Blood router as a real service: hero_proc runs it under a name of its own, with a new database for each run,
# and steps.sh asks it everything over its socket. `make clean` takes the service and its data away.
SHELL := /usr/bin/env bash -eu -o pipefail
BIN := $(abspath ../target)/hrouter
SERVICE := test_hero_router_blood
DATA := $(HOME)/hero/var/$(SERVICE)
SOCKET := $(HOME)/hero/var/sockets/local/$(SERVICE)/rpc_bin.sock
# Its TCP port: the first free one from here.
PORT := 19988
# Of suites that run beside each other each has its own: who starts at the same moment finds the same port free.
PORT_steps := 19900
PORT_signing := 19910
PORT_network := 19920
PORT_drops := 19930
PORT_enclave := 19940
PORT_changed := 19950
PORT_ledger := 19960
# More of the environment, such as HROUTER_STANDS_IN=1: it answers what is asked of hero_router at its own door.
EXTRA :=
HNAV := $(abspath ../../blood_navigator/target)/hnav
NR := $(shell date +%Y%m%d_%H%M%S)
# A folder for each start: the drops and pools of a router are beside its store, and those of a run before would come along.
FILE := $(DATA)/$(NR)/integration.sqlite

.PHONY: changed alone all_at_once doorway crowd all build run start steps signing network ledger settings drops pair pages restart compare compare_answers compare_mcp compare_flows compare_pages compare_repos live stop logs clean
all: ## build, start, every step, stop
	@$(MAKE) --no-print-directory build
	@$(MAKE) --no-print-directory run

build:
	@$(MAKE) --no-print-directory -C .. release

run: ## start, every step, stop
	@trap '$(MAKE) -s stop' EXIT; $(MAKE) -s start NR=$(NR); $(MAKE) -s steps

start: ## put the server under hero_proc and wait until it answers
	@mkdir -p $(dir $(FILE))
	hproc -q service add $(SERVICE) --description "test of blood_router: make -C integration_tests clean"
	hproc -q service add-job $(SERVICE) server --exec "exec env $(EXTRA) HROUTER_PORT=$(PORT) $(BIN) --server $(SERVICE) $(FILE)" --restart on-failure --restart-delay 100
	hproc -q service start $(SERVICE)
	for i in $$(seq 100); do [ -S $(SOCKET) ] && break; sleep 0.05; done
	[ -S $(SOCKET) ] || { hproc service logs $(SERVICE) -n 30; exit 1; }

alone: ## one suite with servers of its own, so that several can run at the same time: make alone SUITE=network
	@trap '$(MAKE) -s stop SERVICE=test_router_$(SUITE)' EXIT; $(MAKE) -s start SERVICE=test_router_$(SUITE) PORT=$(PORT_$(SUITE)) > ../target/start_$(SUITE).log; sleep 1; $(MAKE) -s $(SUITE) SERVICE=test_router_$(SUITE)

all_at_once: ## these four beside each other. The others measure how fast something is, and want the machine for themselves
	@$(MAKE) -s -k -j4 one_steps one_signing one_network one_drops
	@$(MAKE) -s one_changed # its service has made-up ids, which `steps` would find
one_%:
	@$(MAKE) -s alone SUITE=$* > ../target/suite_$*.log 2>&1 && echo "$*: good" || { echo "$* IS NOT GOOD, see target/suite_$*.log"; exit 1; }

steps: ## every step, against the server that `start` started
	@./steps.sh $(BIN) $(SERVICE)

restart: ## its own restart: not together with other tests
	@./restart.sh $(BIN) $(SERVICE)

signing: ## the signing keys: made, approved, used, checked by hero_router and by gpg, and taken away
	@./signing.sh $(BIN) $(SERVICE)

changed: ## a service becomes a newer build, whose methods have other shapes, while the router runs
	@python3 changed.py $(SERVICE)

enclave: ## the same with keys in the Secure Enclave, on a Mac
	@KEYS=mac_secure_enclave ./signing.sh $(BIN) $(SERVICE)

network: ## calls, pages and streams between this one, itself and hero_router. The second router is linked over QUIC
	@LINK=quic ./nodes.sh start $(BIN) $(SERVICE)
	@trap './nodes.sh stop - $(SERVICE)' EXIT; ./network.sh $(BIN) $(SERVICE) $(SERVICE)_far

ledger: ## the apps of a ledger of ../blood_ledger through a client of it, which signs: here, and refused from a second router
	@./nodes.sh start $(BIN) $(SERVICE)
	@trap './nodes.sh stop - $(SERVICE)' EXIT; ./ledger.sh $(BIN) $(SERVICE) $(SERVICE)_far

doorway: ## 60 and 200 calls at the door that wait, while pages and short calls must come through
	@trap '$(MAKE) -s stop' EXIT; $(MAKE) -s stop; $(MAKE) -s start; sleep 1; for n in 60 200; do python3 doorway.py $(SERVICE) $$n 3000 || exit 1; done

crowd: ## many programs with new sessions at once, while this router is its own judge of them, as in the place of hero_router
	@trap '$(MAKE) -s stop' EXIT; $(MAKE) -s stop; $(MAKE) -s start EXTRA=HROUTER_OWN_SESSIONS=1; sleep 1; python3 crowd.py $(SERVICE) $(BIN)

settings: ## the node gets new settings while many ask the router
	@./settings.sh $(BIN) $(SERVICE)

pair: ## two of these routers, of root and of this account, find each other; how fast messages go between them. Needs sudo
	@./pair.sh $(BIN)

# hnav is kept apart, since the one in blood_navigator may be built anew while this runs.
pages: ## every page of the happs router and vaults in the Blood Navigator, with this router behind it
	@$(HNAV) --check ../services/hero_router/happs2/router; $(HNAV) --check ../services/hero_router/happs2/vaults
	@cp $(HNAV) ../target/hnav_test
	@trap '$(MAKE) -s stop' EXIT; $(MAKE) -s start EXTRA=HROUTER_STANDS_IN=1; HERO_ROUTER=$(SERVICE) python3 ../../blood_navigator/examples/test/tour_test.py --hnav $(abspath ../target/hnav_test) $(abspath ../services/hero_router/happs2/router) $(abspath ../services/hero_router/happs2/vaults)

drops: ## drops and pools: here, and together with a second router over the network
	@./nodes.sh start $(BIN) $(SERVICE)
	@trap './nodes.sh stop - $(SERVICE)' EXIT; ./drops.sh $(BIN) $(SERVICE) $(SERVICE)_far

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
	@hproc -q service stop $(SERVICE)

logs: ## what it printed
	@hproc service logs $(SERVICE) -n 50

clean: stop ## take it out of hero_proc, with its databases
	hproc -q service remove $(SERVICE)
	-for s in test_directory_nap test_router_mycelium test_router_mycelium_far $(SERVICE)_far; do hproc -q service remove $$s; done
	rm -f $(HOME)/hero/var/test_hero_router_blood/*_integration*.sqlite*
