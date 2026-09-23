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
          -- rely on: which keys `startAll` marks `Loading` in the dict it
          -- returns. The `fetch` argument itself never affects that dict,
          -- so every test below passes a trivial `\_ _ -> Cmd.none`.
          describe "startAll"
            [ test "an empty entry list produces an empty dict" <|
                \_ ->
                    let
                        ( statuses, _ ) =
                            Assets.startAll [] (\_ _ -> Cmd.none)
                    in
                    statuses |> Expect.equal Dict.empty
            , test "every entry's own key (not its path) is marked Loading" <|
                \_ ->
                    let
                        ( statuses, _ ) =
                            Assets.startAll [ ( "Diner", "Scenes/Diner.json" ), ( "Bank", "Scenes/Bank.json" ) ] (\_ _ -> Cmd.none)
                    in
                    statuses |> Expect.equal (Dict.fromList [ ( "Diner", Loading ), ( "Bank", Loading ) ])
            ]
        , describe "allLoadedDict"
            [ test "an empty dict is trivially Just Dict.empty" <|
                \_ -> Assets.allLoadedDict Dict.empty |> Expect.equal (Just Dict.empty)
            , test "every value Loaded returns Just the unwrapped dict, keys intact" <|
                \_ ->
                    Assets.allLoadedDict (Dict.fromList [ ( "Diner", Loaded 1 ), ( "Bank", Loaded 2 ) ])
                        |> Expect.equal (Just (Dict.fromList [ ( "Diner", 1 ), ( "Bank", 2 ) ]))
            , test "any non-Loaded value (still loading, or failed) makes the whole thing Nothing" <|
                \_ ->
                    Expect.all
                        [ \_ -> Assets.allLoadedDict (Dict.fromList [ ( "Diner", Loaded 1 ), ( "Bank", Loading ) ]) |> Expect.equal Nothing
                        , \_ -> Assets.allLoadedDict (Dict.fromList [ ( "Diner", Loaded 1 ), ( "Bank", Failed "boom" ) ]) |> Expect.equal Nothing
                        ]
                        ()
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
