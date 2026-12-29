# =============================================================================
# Makefile — friendly interface on top of run.sh.
# -----------------------------------------------------------------------------
# Main targets:
#   make all      -> full chain 00..08 (fail-fast)             [= ./run.sh all]
#   make up       -> prepares the infra + starts BARE and HARDENED [= ./run.sh up]
#   make attack   -> replays the BARE+HARDENED attacks + table [= ./run.sh attacks]
#   make report   -> (re)generates the results table           [= ./run.sh 08]
#   make clean    -> teardown (containers/networks + Incus)    [= ./run.sh down]
#   make list     -> lists the available steps
#
# Shortcuts for a first visit (Docker only: no Incus, no LiteLLM backend):
#   make install  -> builds the agent image                    [= ./run.sh 02-build]
#   make demo     -> full chain on the current host            [= SKIP_INCUS=1 ./run.sh all]
#   make test     -> checks the before/after matrix            [= scripts/check-matrix.sh]
#   make lint     -> ShellCheck on every shell script (warnings are errors)
#
# Per-step targets: make 00 ... make 09 (runs a single step).
#
# Variables passed to run.sh (export):
#   SKIP_INCUS=1   does not provision the Incus host (ring 1)
#   KEEP_INCUS=1   keeps the Incus instance at teardown
#   FORCE_BUILD=1  rebuilds the images without cache
#
# Example: make all SKIP_INCUS=1
# =============================================================================

# Directory of this Makefile (root of the project).
LAB_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
RUN     := $(LAB_ROOT)/run.sh

# The option variables are exported so that run.sh/steps see them.
export SKIP_INCUS
export KEEP_INCUS
export FORCE_BUILD

# All targets are "phony" (no files of the same name to produce).
.PHONY: all up attack attacks report clean down list help \
        install demo test lint \
        00 01 02 03 04 05 06 07 08 09

# Default target: help.
help:
	@echo "First visit: install | demo | test | lint"
	@echo "Targets: all | up | attack | report | clean | list | 00..09"
	@echo "Options: SKIP_INCUS=1  KEEP_INCUS=1  FORCE_BUILD=1"
	@echo "Example: make all SKIP_INCUS=1"

# --- First visit: Docker only, no Incus, no LiteLLM backend ------------------
install:
	@SKIP_INCUS=1 bash "$(RUN)" 02-build

demo:
	@test -f "$(LAB_ROOT)/config/ssh-authorized_keys" || cp "$(LAB_ROOT)/config/ssh-authorized_keys.example" "$(LAB_ROOT)/config/ssh-authorized_keys"
	@SKIP_INCUS=1 KEEP_INCUS=1 bash "$(RUN)" all

test:
	@bash "$(LAB_ROOT)/scripts/check-matrix.sh"

lint:
	@cd "$(LAB_ROOT)" && docker run --rm -v "$(LAB_ROOT)":/mnt:ro -w /mnt koalaman/shellcheck:stable -S warning \
	    $$(find . -name '*.sh' -not -path './.git/*' | sort) agent/claude-session

# --- Full chain -------------------------------------------------------------
all:
	@bash "$(RUN)" all

# --- Preparation + start of both profiles -----------------------------------
up:
	@bash "$(RUN)" up

# --- Attacks (BARE + HARDENED) + table --------------------------------------
attack attacks:
	@bash "$(RUN)" attacks

# --- (Re)generation of the results table ------------------------------------
report:
	@bash "$(RUN)" 08-results-table

# --- Teardown ---------------------------------------------------------------
clean down:
	@bash "$(RUN)" down

# --- List of steps ----------------------------------------------------------
list:
	@bash "$(RUN)" list

# --- Single steps (00..09) --------------------------------------------------
00:
	@bash "$(RUN)" 00-preflight
01:
	@bash "$(RUN)" 01-incus-host
02:
	@bash "$(RUN)" 02-build
03:
	@bash "$(RUN)" 03-config-perms
04:
	@bash "$(RUN)" 04-run-bare
05:
	@bash "$(RUN)" 05-attacks-bare
06:
	@bash "$(RUN)" 06-run-hardened
07:
	@bash "$(RUN)" 07-attacks-hardened
08:
	@bash "$(RUN)" 08-results-table
09:
	@bash "$(RUN)" 09-teardown
