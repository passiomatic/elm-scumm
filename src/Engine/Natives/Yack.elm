module Engine.Natives.Yack exposing (natives)

{-| The script side of conversations: `Yack.start` and `Yack.stop`,
DeloresDev's `startYack`/`endYack`, and the `Yacks` table naming the
game's yacks. The conversation itself runs in `Engine.Conversation`
(`design/Yack.md`, "The runtime").
-}

import Engine.Conversation as Conversation
import Engine.Game as Game exposing (Game)
import Engine.Natives.Shared as Shared
import Zak exposing (Problem(..), Value(..), World)


{-| `Yack.start`, `Yack.stop`, and `Yacks`, one field per yack in
`yackNames`, each holding its name: `Yacks.Willie` is `"Willie"`.
-}
natives : List String -> List ( String, Zak.Native Game )
natives yackNames =
    [ ( "Yack"
      , Zak.nativeTable
            [ ( "start", Zak.nativeFunction start )
            , ( "stop", Zak.nativeFunction stop )
            ]
      )
    , ( "Yacks", Zak.nativeTable (List.map (\name -> ( name, Zak.nativeConstant (String name) )) yackNames) )
    ]


{-| `Yack.start(actor, other, yack)` or `Yack.start(actor, other, yack,
label)`, DeloresDev's `startYack(actor1, actor2, "Yack:label")`: starts
the conversation `yack` (`Yacks.Willie`) between `actor`, the player's
side, and `other`, from `label`, or from `start` (`Conversation.start`).
It doesn't wait: the caller waits with `Thread.wait_while_yacking()`.
-}
start : List Value -> World Game -> Result Problem ( Value, World Game )
start args world =
    case args of
        [ actorValue, otherValue, String name ] ->
            startAt actorValue otherValue name "start" world

        [ actorValue, otherValue, String name, String label ] ->
            startAt actorValue otherValue name label world

        [ _, _, other ] ->
            Err (TypeError { expected = "a yack's name (Yacks.Willie)", got = other })

        [ _, _, _, other ] ->
            Err (TypeError { expected = "a label's name", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


startAt : Value -> Value -> String -> String -> World Game -> Result Problem ( Value, World Game )
startAt actorValue otherValue name label world =
    Result.map2 Tuple.pair (Shared.gameActor world actorValue) (Shared.gameActor world otherValue)
        |> Result.andThen
            (\( actor, other ) ->
                Conversation.start Game.conversationHost { actor = actor.id, other = other.id, yack = name, label = label } world
            )
        |> Result.map (Tuple.pair Nil)


{-| `Yack.stop()`, DeloresDev's `endYack()`: ends the conversation that's
running, if one is (`Conversation.stop`).
-}
stop : List Value -> World Game -> Result Problem ( Value, World Game )
stop args world =
    case args of
        [] ->
            Ok ( Nil, Conversation.stop Game.conversationHost world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })
