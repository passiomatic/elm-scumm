.PHONY: manifest sounds guide

all: dev

# The game folder to build and serve: Delores, or another of the same
# shape (`make dev GAME=ManiacMansion`). Shared/, the Zak helpers every
# game includes as `Shared/<file>`, goes along with it.
GAME ?= Delores

# The DeloresDev checkout the sounds are baked from. Not part of `build`:
# Delores/Sounds is committed, so only re-run this to change the conversion.
# Delores only: it converts DeloresDev's own FMOD banks.
DELORESDEV ?= ../DeloresDev

sounds:
	python3 scripts/convert_sounds.py $(DELORESDEV)/Source/FMODSound Delores/Sounds

clean:
	rm -rf build/

manifest:
	python3 scripts/manifest.py $(GAME)

copy:
	mkdir -p build
	cp -r $(GAME) build/
	cp -r Shared build/
	cp Misc/* build/

build: clean copy manifest
	npx elm make src/Main.elm --output build/app.js

build-opt: clean copy manifest
	npx elm make src/Main.elm --optimize --output build/app.js

build-opt2: clean copy manifest
	npx elm-optimize-level-2 src/Main.elm --output build/app.js
	npx terser build/app.js --compress 'pure_funcs="F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9",pure_getters,keep_fargs=false,unsafe_comps,unsafe' | npx terser --mangle --output=build/app.min.js

dev: copy manifest
	npx elm-watch hot

# The integration guide (guide/), into build/guide. Needs mkdocs in .venv:
# python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
guide:
	.venv/bin/mkdocs build --strict -f guide/mkdocs.yml
