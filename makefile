all: run

run:
	elm reactor

clean: 
	rm -r build/

build: clean codegen
	elm make src/Main.elm --output build/app.js

build-opt: clean codegen
	elm make src/Main.elm --optimize --output build/app.js

codegen:
	python3 codegen.py

dev: codegen
	npx elm-watch hot