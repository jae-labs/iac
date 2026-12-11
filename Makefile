.PHONY: ci

ci:
	terraform fmt -check -recursive
