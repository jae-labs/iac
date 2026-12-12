.PHONY: ci test-worker

ci:
	terraform fmt -check -recursive
	$(MAKE) test-worker

test-worker:
	node --test tests/worker.test.mjs
