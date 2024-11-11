all: run

run:
	elm reactor

clean: 
	rm -r build/

build: clean codegen copy
	elm make src/Main.elm --output build/app.js

build-opt: clean codegen copy
	elm make src/Main.elm --optimize --output build/app.js

# codegen:
# 	./codegen.py

sprites: 
	./texture-packer.py game/hero.json > ./src/Artwork/HeroFrames.elm
	./texture-packer.py game/items.json > ./src/Artwork/ItemsFrames.elm

copy: 
	cp ./game/*.png ./art

dev: copy
	npx elm-watch hot