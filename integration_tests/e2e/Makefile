# Tests in containers: whole Heroes of their own, made and driven by the flows here (skill: blood_e2e).
SHELL := /usr/bin/env bash -eu -o pipefail
ROOT := $(abspath ../..)
.PHONY: performance build
performance: build ## both routers under the same load, about 3 minutes; writes docs/performance.md
	@python3 performance/report.py
build:
	@$(MAKE) --no-print-directory -C $(ROOT) release
	@cc -O2 -Wall -static -pthread performance/load.c -o $(ROOT)/target/load
