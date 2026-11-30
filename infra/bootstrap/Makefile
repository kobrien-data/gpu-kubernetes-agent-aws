# Makefile for the bootstrap stack (Terraform remote-state bucket).
#
#   make up            - init + apply (create the state bucket)
#   make down          - destroy the stack
#   make verify-clean  - assert nothing is left running / no drift

TERRAFORM ?= terraform

.PHONY: up down verify-clean

## up: initialise providers and apply the bootstrap stack.
up:
	$(TERRAFORM) init -input=false
	$(TERRAFORM) apply -input=false -auto-approve

## down: tear the stack down.
## NOTE: the state bucket has `prevent_destroy = true`. Remove that lifecycle
## guard (or taint/replace deliberately) before this can delete the bucket.
down:
	$(TERRAFORM) destroy -input=false -auto-approve

## verify-clean: fail if any resources remain or the config has drifted.
## Passes only when `terraform state list` is empty AND a plan shows no changes.
verify-clean:
	@$(TERRAFORM) init -input=false >/dev/null
	@if [ -n "$$($(TERRAFORM) state list 2>/dev/null)" ]; then \
		echo "NOT CLEAN: resources still present in state:"; \
		$(TERRAFORM) state list; \
		exit 1; \
	fi
	@$(TERRAFORM) plan -input=false -detailed-exitcode >/dev/null 2>&1; \
	code=$$?; \
	if [ $$code -eq 0 ]; then \
		echo "CLEAN: no resources in state, no planned changes."; \
	elif [ $$code -eq 2 ]; then \
		echo "NOT CLEAN: plan reports pending changes."; \
		exit 1; \
	else \
		echo "ERROR: terraform plan failed (exit $$code)."; \
		exit $$code; \
	fi
