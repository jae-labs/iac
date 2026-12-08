.PHONY: ci

ci:
	python3 -m unittest discover -s scripts -v
