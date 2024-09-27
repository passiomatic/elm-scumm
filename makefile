all: run

run:
	elm reactor

clean: 
	rm -r build/

build: clean
	elm make src/Main.elm

build-opt:
	elm make src/Main.elm --optimize

codegen:
	python3 codegen.py

dev:
	npx elm-watch hot