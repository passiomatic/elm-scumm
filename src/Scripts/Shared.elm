module Scripts.Shared exposing (actorSay, addTag, doorScript, exitRoomViaDoor, hasTag, removeTag, say, setSpriteIndex, wait, walkToPosition)

import Actor exposing (Actor, ActorScript, WorldChange(..))
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Game exposing (ActorId, RoomId)


textSpeed =
    0.055



-- HERO SHORTCUTS


say : String -> WorldChange
say text =
    actorSay Actor.heroId text


walkToPosition : Vec2 -> WorldChange
walkToPosition position =
    StartActorWalkTo Actor.heroId position


exitRoomViaDoor : Actor -> WorldChange
exitRoomViaDoor door =
    case Actor.link "exitTo" door of
        Just otherDoorId ->
            ChangeRoom Actor.heroId otherDoorId

        Nothing ->
            say "Weird, this door leads nowhere."



-- GENERIC ACTOR
-- getActor actorId actors
--     Dict.get  actorId  actors


setSpriteIndex : ActorId -> Int -> WorldChange
setSpriteIndex actorId index =
    ActorSetSprite actorId index


actorSay : ActorId -> String -> WorldChange
actorSay actorId text =
    let
        timeout =
            -- TODO count words not chars
            max 0.7 (toFloat (String.length text) * textSpeed)
    in
    ActorSay actorId text timeout



-- TAGS


hasTag : String -> Actor -> Bool
hasTag value actor =
    Actor.hasTag value actor


addTag : ActorId -> String -> WorldChange
addTag actorId tag =
    ActorTagUpdate actorId (Actor.addTag tag)


removeTag : ActorId -> String -> WorldChange
removeTag actorId tag =
    ActorTagUpdate actorId (Actor.removeTag tag)



-- MISC.


wait : Float -> WorldChange
wait timeout =
    Wait timeout



-- DOORS


doorOpenIndex =
    1


doorClosedIndex =
    0


doorScript : ActorScript
doorScript =
    Actor.defaultScripts
        |> Actor.setWalkScript
            (\door _ ->
                if door |> hasTag "open" then
                    [ exitRoomViaDoor door ]

                else
                    []
            )
        |> Actor.setOpenScript
            (\door _ ->
                if hasTag "open" door then
                    [ say "It is already open."
                    ]

                else
                    [ addTag door.id "open"
                    , wait 0.6
                    , setSpriteIndex door.id doorOpenIndex
                    ]
            )
        |> Actor.setCloseScript
            (\door _ ->
                if not (hasTag "open" door) then
                    [ say "It is already closed."
                    ]

                else
                    [ removeTag door.id "open"
                    , wait 0.6
                    , setSpriteIndex door.id doorClosedIndex
                    ]
            )
