all: run

run:
	elm reactor

clean: 
	rm -r build/

build: clean codegen
	elm make src/Main.elm

build-opt: clean codegen
	elm make src/Main.elm --optimize

codegen:
	python3 codegen.py

dev: codegen
	npx elm-watch hot