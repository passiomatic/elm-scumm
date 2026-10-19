.PHONY: manifest sounds guide

all: dev

# The DeloresDev checkout the sounds are baked from. Not part of `build`:
# Game/Sounds is committed, so only re-run this to change the conversion.
DELORESDEV ?= ../DeloresDev

sounds:
	python3 scripts/convert_sounds.py $(DELORESDEV)/Source/FMODSound Game/Sounds

clean:
	rm -rf build/

# Hardcoded to "Game" for now -- makes explicit which game this build is
# for. Revisit if/when a second game folder actually shows up.
manifest:
	python3 scripts/manifest.py Game

copy:
	mkdir -p build
	cp -r Game build/
	cp Misc/* build/

build: clean copy manifest
	elm make src/Main.elm --output build/app.js

build-opt: clean copy manifest
	elm make src/Main.elm --optimize --output build/app.js

build-opt2: clean copy manifest
	npx elm-optimize-level-2 src/Main.elm --output build/app.js
	npx terser build/app.js --compress 'pure_funcs="F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9",pure_getters,keep_fargs=false,unsafe_comps,unsafe' | npx terser --mangle --output=build/app.min.js

dev: copy manifest
	npx elm-watch hot

# The integration guide (guide/), into build/guide. Needs mkdocs in .venv:
# python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
guide:
	.venv/bin/mkdocs build --strict -f guide/mkdocs.yml
