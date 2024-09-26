all: run

run:
	elm reactor

build:
	elm make src/Main.elm

build-opt:
	elm make src/Main.elm --optimize

codegen:
	python3 codegen.py