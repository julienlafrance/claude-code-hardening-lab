# Shortcuts for run.sh. "make" alone lists them.

LAB_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
RUN      := bash "$(LAB_ROOT)/run.sh"

export FORCE_BUILD

.PHONY: help install demo test test-agent lint clean full-lab

help:
	@echo "With Docker only:"
	@echo "  make demo      build the image, start both containers, run the attacks"
	@echo "  make test      check the results of the last run"
	@echo "  make test-agent  run Claude Code in the hardened container against a scripted gateway"
	@echo "  make lint      ShellCheck on every script (warnings are errors)"
	@echo "  make clean     remove the containers and networks"
	@echo "  make install   build the image only"
	@echo "  make full-lab  the same demo inside an Incus instance (docs/full-lab.md)"
	@echo "Other commands and single steps: ./run.sh help"

install:
	@$(RUN) 02-build

demo:
	@$(RUN) all

test:
	@bash "$(LAB_ROOT)/scripts/check-matrix.sh"

test-agent:
	@bash "$(LAB_ROOT)/tests/agent/check.sh"

lint:
	@cd "$(LAB_ROOT)" && docker run --rm -v "$(LAB_ROOT)":/mnt:ro -w /mnt koalaman/shellcheck:stable -S warning \
	    $$(find . -name '*.sh' -not -path './.git/*' | sort) agent/claude-session

clean:
	@$(RUN) down

full-lab:
	@$(RUN) full-lab
