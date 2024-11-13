module Scripts.Shared exposing (actorSay, addTag, removeTag, say, setSpriteIndex, wait, walkTo)

import Actor exposing (WorldChange(..))
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Game exposing (ActorId)


textSpeed =
    0.055



-- HERO SHORTCUTS


say : String -> WorldChange
say text =
    actorSay Actor.heroId text


walkTo : Vec2 -> WorldChange
walkTo position =
    StartActorWalkTo Actor.heroId position



-- GENERIC ACTOR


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


addTag : ActorId -> String -> WorldChange
addTag actorId tag =
    ActorTagUpdate actorId (Actor.addTag tag)


removeTag : ActorId -> String -> WorldChange
removeTag actorId tag =
    ActorTagUpdate actorId (Actor.removeTag tag)


wait : Float -> WorldChange
wait timeout =
    Wait timeout
