# Read me

This repository contains a game engine written in Elm, inspired by the [SCUMM engine][s] used in classic point-and-click adventure games. It also includes a scene editor and an animation browser for creating and managing game assets.

## Quick start

This project uses [elm-watch][1] to recompile Elm code after each change and elm-test to running code tests. You should install these dependencies before running anything else. 

Do this by running:

    npm ci 

Then you can run `npm run dev` to start elm-watch. The `index.html` served by elm-watch has direct links to the game and the other web apps.

## Build the dococumentation

The project uses [mkdocs][m] to convert the Markdown files into browsable HTML pages.

Create a Pyhton virtual env and install all the required mkdocs dependencies with:

    python -m venv .venv            
    source .venv/bin/activate
    pip install -r requrements.txt

Then run:

    npm run guide

[1]: https://github.com/lydell/elm-watch
[s]: https://en.wikipedia.org/wiki/SCUMM
[m]: https://www.mkdocs.org