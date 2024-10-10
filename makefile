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
	./codegen.py

sprites: 
	./texture-packer.py game/entities.json

dev: codegen
	npx elm-watch hot