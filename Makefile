# Two labs, one shape. LAB picks the lab; every target reads the same scripts,
# and each lab's names (cluster, context, namespaces, app) live in
# scripts/lib.sh, once.
#
#   make up            lab 01, a kind cluster called dns-lab
#   make up LAB=02     lab 02, a kind cluster called dns-upgrade-lab

LAB ?= 01
LAB_CONTEXT ?=
export LAB
export LAB_CONTEXT

LAB_DIR = $(shell LAB="$(LAB)" LAB_CONTEXT="$(LAB_CONTEXT)" ./scripts/lab-dir.sh dir)

.PHONY: up deploy check premise hints solution reset down test

up:       ; ./scripts/up.sh
deploy:   ; ./scripts/up.sh --deploy-only
check:    ; ./scripts/check.sh
premise:  ; ./scripts/check.sh premise
hints:    ; ./scripts/hints.sh $(LEVEL)
solution: ; @cat "$(LAB_DIR)/solution/SOLUTION.md"
reset:    ; ./scripts/reset.sh
down:     ; ./scripts/down.sh
test:     ; python3 "$(LAB_DIR)/tests/test_server.py" && python3 "$(LAB_DIR)/tests/test_manifests.py"
