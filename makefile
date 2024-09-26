all: run

run:
	elm reactor

codegen:
	python3 codegen.py