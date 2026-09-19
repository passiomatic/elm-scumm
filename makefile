.PHONY: guide

all: dev

clean: 
	rm -rf build/

copy:
	mkdir -p build
	cp -r Game build/
	cp -r Animation build/
	cp -r SpriteSheets build/
	cp Misc/* build/

build: clean copy
	elm make src/Main.elm --output build/app.js

build-opt: clean copy
	elm make src/Main.elm --optimize --output build/app.js

build-opt2: clean copy
	npx elm-optimize-level-2 src/Main.elm --output build/app.js
	npx terser build/app.js --compress 'pure_funcs="F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9",pure_getters,keep_fargs=false,unsafe_comps,unsafe' | npx terser --mangle --output=build/app.min.js

guide:
	.venv/bin/mkdocs build -f Guide/mkdocs.yml

dev: copy
	npx elm-watch hot
