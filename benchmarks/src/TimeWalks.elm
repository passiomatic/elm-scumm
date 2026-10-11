port module TimeWalks exposing (main)

{-| Runs one walk (`Walks.all`, by index) through `Engine.Pathfinding.findPath`
when it starts, and reports how many legs the path has.
`benchmarks/time-walks.mjs` starts it once per call it times; an index
past the end reports the walks' names instead.
-}

import Engine.Pathfinding as Pathfinding
import Walks


port legs : Int -> Cmd msg


port names : List String -> Cmd msg


main : Program Int () ()
main =
    Platform.worker
        { init = \index -> ( (), run index )
        , update = \_ model -> ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }


run : Int -> Cmd msg
run index =
    case List.drop index Walks.all of
        walk :: _ ->
            legs (List.length (Pathfinding.findPath walk.walkboxes walk.from walk.to))

        [] ->
            names (List.map .name Walks.all)
