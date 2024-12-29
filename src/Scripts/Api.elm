module Scripts.Api exposing (..)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Script(..), WorldChange(..))
import Room
import Sprite


actorNotFound : Actor
actorNotFound =
    -- Actor showing an error texture
    Actor.fromDef
        { id = "$ActorNotFound"
        , atlas = Sprite.defaultAtlas
        , sprites = Sprite.default
        , icon = Nothing
        , script = emptyScript
        }



-- SCRIPT


{-| A script that doesn't return any world change.
-}
emptyScript : Script
emptyScript =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \_ _ -> []
        , use = \_ _ -> []
        , useWith = \_ _ _ -> []
        , talkTo = \_ _ -> []
        , pickUp = \_ _ -> []
        , open = \_ _ -> []
        , close = \_ _ -> []
        }


{-| Minimal script for interactive actors.
-}
basicScript : Script
basicScript =
    emptyScript
        |> onLook (\target _ -> [ heroSayNoWait target.description ])
        |> onUse (\_ _ -> [ heroSayNoWait "It doesn't seem to work." ])


{-| Base script for NPC interactions.
-}
npcScript : Script
npcScript =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \target _ -> [ heroSayNoWait target.description ]
        , use = \_ _ -> [ heroSayNoWait "It would be unpolite." ]
        , useWith = \_ _ _ -> [ heroSayNoWait "It would be unpolite." ]
        , talkTo = \_ _ -> [ heroSayNoWait "I'd better not to bother him" ]
        , pickUp = \_ _ -> []
        , open = \_ _ -> []
        , close = \_ _ -> []
        }


{-| An actor which is tagged as "item" can be picked up.
-}
itemScript : Script
itemScript =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \target _ -> [ heroSayNoWait target.description ]
        , use = \_ _ -> [ heroSayNoWait "It doesn't seem to work." ]
        , useWith = \_ _ _ -> [ heroSayNoWait "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp =
            \item _ ->
                if hasTag "item" item && not (inInventory item) then
                    [ heroSay "Uhm, this might be useful later."
                    , wait 0.4
                    , heroPickUp item
                    ]

                else
                    [ heroSayNoWait "I cannot pick that up."
                    ]
        , open = \_ _ -> [ heroSayNoWait "It doesn't seem to open." ]
        , close = \_ _ -> [ heroSayNoWait "I cannot close that." ]
        }


onWalk =
    Actor.setWalkScript


onLook =
    Actor.setLookAtScript


onClose =
    Actor.setCloseScript


onOpen =
    Actor.setOpenScript


onUse =
    Actor.setUseScript


onPickUp =
    Actor.setPickUpScript


onTalk =
    Actor.setTalkScript



-- HERO SHORTCUTS


heroSay : String -> WorldChange
heroSay text =
    ActorSay Actor.heroId text True


heroSayNoWait : String -> WorldChange
heroSayNoWait text =
    ActorSay Actor.heroId text False


heroExitRoomViaDoor : Actor -> WorldChange
heroExitRoomViaDoor door =
    case Actor.link "exitTo" door of
        Just otherDoorId ->
            ChangeRoom Actor.heroId otherDoorId

        Nothing ->
            error ("Door " ++ door.id ++ " doesn't have an 'exitTo' link.")


{-| Make hero to pick up the given item.
-}
heroPickUp : Actor -> WorldChange
heroPickUp item =
    ActorPickUp item.id



-- GENERIC ACTOR


getActor : ActorId -> Dict ActorId Actor -> Actor
getActor actorId actors =
    Dict.get actorId actors
        |> Maybe.withDefault actorNotFound


{-| Set a new sprite to the given actor.
-}
setSpriteIndex : Int -> Actor -> WorldChange
setSpriteIndex index actor =
    ActorSetSprite actor.id index


{-| Make the actor id to say the given text.
-}
say : String -> ActorId -> WorldChange
say text actorId =
    ActorSay actorId text True


sayNoWait : String -> ActorId -> WorldChange
sayNoWait text actorId =
    ActorSay actorId text False



-- TAGS


hasTag : String -> Actor -> Bool
hasTag value actor =
    Actor.hasTag value actor


addTag : String -> Actor -> WorldChange
addTag tag actor =
    ActorTagUpdate actor.id (Actor.addTag tag)


removeTag : String -> Actor -> WorldChange
removeTag tag actor =
    ActorTagUpdate actor.id (Actor.removeTag tag)



-- MISC.


error : String -> WorldChange
error message =
    ScriptError message


{-| Tell the game engine to wait for the number of seconds.
-}
wait : Float -> WorldChange
wait timeout =
    Wait timeout


{-| Check if given actor is in inventory.
-}
inInventory : Actor -> Bool
inInventory item =
    item.roomId == Just Room.inventoryId
