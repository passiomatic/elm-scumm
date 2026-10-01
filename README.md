# Elm SCUMM

This repository contains a game engine written in Elm, inspired by the [SCUMM engine][s] used in classic point-and-click adventure games. It also includes a scene editor and an animation browser for creating and managing game assets.

![Delores screenshot](./screenshot.jpg)

## Quick start

This project uses [elm-watch][1] to compile Elm code after each change and elm-test to running code tests. You should install these dependencies before running anything else. 

Do this by running:

    npm ci 

Then you can run `make dev` to copy several essential files into `./build` and start elm-watch: 

    ...
    server: http://localhost:53634, network: http://192.168.15.169:53634

The default `index.html` served by elm-watch has direct links to the game and other web apps.

## Build the game

This makefile task will use the Elm compiler with full optmization to build a ready-to-deploy game:

    make build-opt


[1]: https://lydell.github.io/elm-watch/
[s]: https://en.wikipedia.org/wiki/SCUMM