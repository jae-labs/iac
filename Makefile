.PHONY: ci

ci:
	terraform fmt -check -recursive
	node --test tests/worker.test.mjs
