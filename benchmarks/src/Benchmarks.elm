module Benchmarks exposing (suite)

{-| elm-bench suite for time-sensitive engine code. Run from the repo root:

    npx elm-bench run --project benchmarks

elm-bench runs each benchmark at least 3,125 times, so it suits code that
takes micro- to milliseconds a call. For anything slower, time single calls
with `benchmarks/time-walks.mjs` instead.

-}

import Bench exposing (Benchmark)
import Engine.Pathfinding as Pathfinding
import Walks


suite : Benchmark
suite =
    Bench.describe "Engine.Pathfinding.findPath"
        (List.map
            (\walk -> Bench.benchmark walk.name (\_ -> Pathfinding.findPath walk.walkboxes walk.from walk.to))
            Walks.all
        )
