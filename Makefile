SHELL := /bin/bash
.DEFAULT_GOAL := help

APPS  := $(wildcard apps/*/Chart.yaml)
INFRA := $(wildcard infra/*/Chart.yaml)
ALL   := $(APPS) $(INFRA)

.PHONY: help deps lint template diff clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk -F':.*?## ' '{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

deps: ## Resolve chart dependencies and refresh every Chart.lock (needs network)
	@for c in $(ALL); do \
	  d=$$(dirname $$c); \
	  echo "==> $$d"; \
	  helm dependency update "$$d" || exit 1; \
	done
	@echo
	@echo "Chart.lock updated. REVIEW THE DIFF before committing:"
	@echo "  git diff -- '**/Chart.lock'"

lint: ## helm lint every chart in the repo
	@for c in charts/web/Chart.yaml $(ALL); do \
	  d=$$(dirname $$c); \
	  echo "==> $$d"; \
	  helm lint "$$d" || exit 1; \
	done

template: ## Render every app+infra chart to stdout (catches template errors)
	@for c in $(ALL); do \
	  d=$$(dirname $$c); \
	  echo "# ================ $$d ================"; \
	  helm template "$$(basename $$d)" "$$d" || exit 1; \
	done

diff: ## Show what ArgoCD would change (needs cluster access via tailnet)
	@command -v argocd >/dev/null || { echo "argocd CLI not installed"; exit 1; }
	@argocd app list -o name | xargs -I{} sh -c 'echo "==> {}"; argocd app diff {} || true'

clean: ## Remove downloaded dependency tarballs
	@find . -name '*.tgz' -path '*/charts/*' -delete
	@echo "cleaned"
