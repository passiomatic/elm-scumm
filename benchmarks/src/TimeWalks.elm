port module TimeWalks exposing (main)

{-| Runs one timed task when it starts, picked by index:
`Engine.Pathfinding.findPath` on a walk (`Walks.all`), then
`Engine.Pathfinding.regions` on a scene (`Walks.scenes`). It reports the
number of legs or of regions. `benchmarks/time-walks.mjs` starts it once
per call it times; an index past the end reports the tasks' names
instead.
-}

import Engine.Pathfinding as Pathfinding
import Walks


port result : Int -> Cmd msg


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
    case ( List.drop index Walks.all, List.drop (index - List.length Walks.all) Walks.scenes ) of
        ( walk :: _, _ ) ->
            result (List.length (Pathfinding.findPath walk.regions walk.from walk.to))

        ( [], scene :: _ ) ->
            result (List.length (Pathfinding.regions scene.walkboxes))

        ( [], [] ) ->
            names (List.map (\walk -> "findPath, " ++ walk.name) Walks.all ++ List.map (\scene -> "regions, " ++ scene.name) Walks.scenes)
