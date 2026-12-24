# Lab 01: the service name that points somewhere else.
# Every target is a thin wrapper around scripts/, which pins kubectl to the lab
# context (kind-dns-lab by default).

LAB_CONTEXT ?= kind-dns-lab
export LAB_CONTEXT

.PHONY: up deploy check premise hints solution reset down test

up:       ; ./scripts/up.sh
deploy:   ; ./scripts/up.sh --deploy-only
check:    ; ./scripts/check.sh
premise:  ; ./scripts/check.sh premise
hints:    ; ./scripts/hints.sh $(LEVEL)
solution: ; @cat labs/01-shadowed-name/solution/SOLUTION.md
reset:    ; ./scripts/reset.sh
down:     ; ./scripts/down.sh
test:     ; python3 labs/01-shadowed-name/tests/test_server.py && python3 labs/01-shadowed-name/tests/test_manifests.py
