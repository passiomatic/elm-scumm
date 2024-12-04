all: run

run:
	elm reactor

clean: 
	rm -r build/

build: clean copy
	elm make src/Main.elm --output build/app.js

build-opt: clean copy
	elm make src/Main.elm --optimize --output build/app.js

sprites: 
	./texture-packer.py game/hero.json > ./src/Artwork/HeroFrames.elm
	./texture-packer.py game/items.json > ./src/Artwork/ItemsFrames.elm

rooms:
	./walk.py

copy: 
	cp ./game/*.png ./art

dev: copy
	npx elm-watch hot

web:
	python -m http.server 8000
