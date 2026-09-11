module Test.Engine.Assets exposing (suite)

import Dict
import Engine.Assets as Assets exposing (LoadStatus(..))
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Assets"
        [ -- `Cmd` is opaque in Elm and can't meaningfully be compared with
          -- `Expect.equal`/`notEqual` -- these tests instead check the one
          -- thing that's actually observable and that callers actually
          -- rely on: whether `request` marks the key `Loading` (the
          -- "fetch was kicked off" branch) or leaves `statuses` untouched
          -- (the "already settled/in-flight, no-op" branch). The `fetch`
          -- argument itself is irrelevant to which branch runs, so every
          -- test below passes a trivial `\_ -> Cmd.none`.
          describe "request"
            [ test "an unseen key (Dict.get returns Nothing) is marked Loading" <|
                \_ ->
                    let
                        ( newStatuses, _ ) =
                            Assets.request "Diner" Dict.empty (\_ -> Cmd.none)
                    in
                    Dict.get "Diner" newStatuses |> Expect.equal (Just Loading)
            , test "an already-Loading key is left alone and not re-fetched" <|
                \_ ->
                    let
                        statuses =
                            Dict.singleton "Diner" Loading

                        ( newStatuses, _ ) =
                            Assets.request "Diner" statuses (\_ -> Cmd.none)
                    in
                    newStatuses |> Expect.equal statuses
            , test "an already-Loaded key is left alone and not re-fetched" <|
                \_ ->
                    let
                        statuses =
                            Dict.singleton "Diner" (Loaded "geometry")

                        ( newStatuses, _ ) =
                            Assets.request "Diner" statuses (\_ -> Cmd.none)
                    in
                    newStatuses |> Expect.equal statuses
            , test "a Failed key is left alone too -- no automatic retry storm" <|
                \_ ->
                    let
                        statuses =
                            Dict.singleton "Diner" (Failed "network error")

                        ( newStatuses, _ ) =
                            Assets.request "Diner" statuses (\_ -> Cmd.none)
                    in
                    newStatuses |> Expect.equal statuses
            , test "an explicit NotAsked key does get (re-)fetched, unlike Failed" <|
                \_ ->
                    let
                        statuses =
                            Dict.singleton "Diner" NotAsked

                        ( newStatuses, _ ) =
                            Assets.request "Diner" statuses (\_ -> Cmd.none)
                    in
                    Dict.get "Diner" newStatuses |> Expect.equal (Just Loading)
            ]
        , describe "map2"
            [ test "both Loaded combines them" <|
                \_ ->
                    Assets.map2 (\a b -> a ++ b) (Loaded "a") (Loaded "b")
                        |> Expect.equal (Loaded "ab")
            , test "either Failed wins, even if the other is still Loading" <|
                \_ ->
                    Expect.all
                        [ \_ -> Assets.map2 (\a b -> a ++ b) (Failed "boom") Loading |> Expect.equal (Failed "boom")
                        , \_ -> Assets.map2 (\a b -> a ++ b) Loading (Failed "boom") |> Expect.equal (Failed "boom")
                        ]
                        ()
            , test "otherwise (still Loading/NotAsked on either side) collapses to Loading" <|
                \_ ->
                    Expect.all
                        [ \_ -> Assets.map2 (\a b -> a ++ b) (Loaded "a") Loading |> Expect.equal Loading
                        , \_ -> Assets.map2 (\a b -> a ++ b) NotAsked (Loaded "b") |> Expect.equal Loading
                        ]
                        ()
            ]
        , describe "allLoaded"
            [ test "an empty list is trivially Just []" <|
                \_ -> Assets.allLoaded [] |> Expect.equal (Just [])
            , test "every entry Loaded returns Just the values, in order" <|
                \_ -> Assets.allLoaded [ Loaded 1, Loaded 2, Loaded 3 ] |> Expect.equal (Just [ 1, 2, 3 ])
            , test "any non-Loaded entry (still loading, or failed) makes the whole thing Nothing" <|
                \_ ->
                    Expect.all
                        [ \_ -> Assets.allLoaded [ Loaded 1, Loading, Loaded 3 ] |> Expect.equal Nothing
                        , \_ -> Assets.allLoaded [ Loaded 1, Failed "boom" ] |> Expect.equal Nothing
                        ]
                        ()
            ]
        ]
