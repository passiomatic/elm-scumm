module Actor exposing
    ( absHitBox
    , absPivot
    , absUsePosition
    , addTag
    , decreaseStat
    , dimensions
    , findAt
    , fromDef
    , get
    , getSafe
    , hasTag
    , heroId
    , increaseStat
    , isCloseTo
    , link
    , placeIntoRoom
    , removeFromRoom
    , removeTag
    , render
    , renderBalloon
    , runScript
    , setAllowsScaling
    , setAtlas
    , setBalloon
    , setCloseScript
    , setDescription
    , setDirection
    , setHitBox
    , setInteractive
    , setLink
    , setLookAtScript
    , setName
    , setOpenScript
    , setPickUpScript
    , setPivot
    , setPosition
    , setRoom
    , setSprites
    , setStat
    , setTalkScript
    , setUseDirection
    , setUsePosition
    , setUseScript
    , setVisible
    , setWalkScript
    , spriteIndex
    , stat
    , update
    , walkTo
    )

{-| Actor type helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorDef, ActorId, Balloon(..), Movement(..), RoomId, Script(..), ScriptContext, Verb(..), WorldChange(..))
import Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A
import List.Zipper as Zipper exposing (Zipper)
import Room
import Set exposing (Set)
import Sprite exposing (Atlas(..), Sprite(..))
import Time exposing (Posix)


heroId =
    "$Hero"


setName : String -> Actor -> Actor
setName value actor =
    { actor | name = value }


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    { actor | position = position }


setUsePosition : Vec2 -> Actor -> Actor
setUsePosition value actor =
    { actor | usePosition = value }


setUseDirection : Direction -> Actor -> Actor
setUseDirection value actor =
    { actor | useDirection = value }


setPivot : Vec2 -> Actor -> Actor
setPivot pivot actor =
    { actor | pivot = pivot }


setAllowsScaling : Bool -> Actor -> Actor
setAllowsScaling value actor =
    { actor | allowsScaling = value }


setDirection : Direction -> Actor -> Actor
setDirection direction actor =
    { actor | direction = direction }


setDescription : String -> Actor -> Actor
setDescription description actor =
    { actor | description = description }


setHitBox : Rect -> Actor -> Actor
setHitBox rect actor =
    { actor | hitBox = rect }


setRoom : RoomId -> Actor -> Actor
setRoom roomId actor =
    { actor | roomId = Just roomId }


setSprites : Zipper ( Int, Sprite ) -> Actor -> Actor
setSprites sprites actor =
    { actor | sprites = sprites }


setAtlas : Atlas -> Actor -> Actor
setAtlas value actor =
    { actor | atlas = value }


setInteractive : Bool -> Actor -> Actor
setInteractive value actor =
    { actor | interactive = value }


setVisible : Bool -> Actor -> Actor
setVisible value actor =
    { actor | visible = value }


textSpeed =
    0.075


setBalloon : String -> Bool -> Actor -> Actor
setBalloon text wait actor =
    let
        timeout =
            max 0.7 (toFloat (String.length text) * textSpeed)

        -- color =
        --     -- @@TODO use ActorDef.textColor
        --     if actor.id == heroId then
        --         Color.white
        --     else
        --         Color.yellow
        data =
            { text = text
            , timeout = timeout
            , wait = wait
            }
    in
    { actor | balloon = Balloon data }


spriteIndex actor =
    Zipper.current actor.sprites
        |> Tuple.first


removeFromRoom actor =
    { actor | roomId = Nothing }


placeIntoRoom : Vec2 -> Direction -> RoomId -> Actor -> Actor
placeIntoRoom position direction roomId actor =
    let
        index =
            Direction.toInt direction

        newSprites =
            Zipper.findFirst (\( idx, _ ) -> idx == index) actor.sprites
                |> Maybe.withDefault actor.sprites
    in
    { actor
        | roomId = Just roomId
        , sprites = newSprites
        , direction = direction
    }
        |> setPosition (Vector2.sub position actor.pivot)


absHitBox : Actor -> Rect
absHitBox actor =
    let
        rect =
            actor.hitBox
    in
    { rect | position = vec2 (actor.position.x + rect.position.x) (actor.position.y + rect.position.y) }


absPivot : Actor -> Vec2
absPivot actor =
    let
        p =
            actor.pivot
    in
    vec2 (actor.position.x + p.x) (actor.position.y + p.y)


absUsePosition : Actor -> Vec2
absUsePosition actor =
    let
        p =
            actor.usePosition
    in
    vec2 (actor.position.x + p.x) (actor.position.y + p.y)


make : ActorId -> String -> Actor
make id name =
    { id = id
    , name = name
    , position = Vector2.zero
    , zOrder = 1
    , pivot = Vector2.zero
    , allowsScaling = False
    , direction = East
    , description = ""
    , hitBox = Geometry.rectZero
    , usePosition = Vector2.zero
    , useDirection = East
    , tags = Set.empty
    , stats = Dict.empty
    , links = Dict.empty
    , visible = True
    , interactive = True
    , defaultVerb = Look
    , roomId = Nothing
    , atlas = Sprite.defaultAtlas
    , sprites = Sprite.default
    , icon = Nothing
    , scripts = defaultScripts
    , movement = Idle
    , balloon = Silent
    , textColor = Color.white
    }


{-| Create an usable actor in editor from a definition record.
@@TODO Rename to make
-}
fromDef : ActorDef -> Actor
fromDef def =
    { id = def.id
    , name = def.id
    , position = Vector2.zero
    , zOrder = 1
    , pivot = Vector2.zero
    , allowsScaling = False
    , direction = East
    , description = "No description."
    , hitBox = Geometry.rectZero
    , usePosition = Vector2.zero
    , useDirection = East
    , tags = Set.empty
    , stats = Dict.empty
    , links = Dict.empty
    , visible = True
    , interactive = True
    , defaultVerb = Look
    , roomId = Nothing
    , atlas = def.atlas
    , sprites = def.sprites
    , icon = def.icon
    , scripts = def.script
    , movement = Idle
    , balloon = Silent
    , textColor = Color.white
    }



-- SCRIPT


defaultScripts : Script
defaultScripts =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \target _ -> [ say target.description ]
        , use = \_ _ -> [ say "It doesn't seem to work." ]
        , useWith = \_ _ _ -> [ say "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp =
            \target _ ->
                if hasTag "item" target then
                    [ say "Uhm, this might be useful later."

                    -- , wait 0.6
                    , ActorPickUp target.id
                    ]

                else
                    [ say "I cannot pick that up."
                    ]
        , open = \_ _ -> [ say "It doesn't seem to open." ]
        , close = \_ _ -> [ say "I cannot close that." ]
        }


setLookAtScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setLookAtScript fn (Script script) =
    Script { script | lookAt = fn }


setUseScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setUseScript fn (Script script) =
    Script { script | use = fn }


setWalkScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setWalkScript fn (Script script) =
    Script { script | walkTo = fn }


setOpenScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setOpenScript fn (Script script) =
    Script { script | open = fn }


setCloseScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setCloseScript fn (Script script) =
    Script { script | close = fn }


setPickUpScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setPickUpScript fn (Script script) =
    Script { script | pickUp = fn }


setTalkScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setTalkScript fn (Script script) =
    Script { script | talkTo = fn }



-- TAGS


{-| Add a tag to an actor.
-}
addTag : String -> Actor -> Actor
addTag value actor =
    { actor | tags = Set.insert value actor.tags }


{-| Remove an tag from an actor. If the tag is not found, no changes are made.
-}
removeTag : String -> Actor -> Actor
removeTag value actor =
    { actor | tags = Set.remove value actor.tags }


{-| Check if the actor has the given tag.
-}
hasTag : String -> Actor -> Bool
hasTag value actor =
    Set.member value actor.tags



-- LINKS


{-| Add a link to an actor. The key is the type of relationship, and the value is intended to be the id of another actor.
-}
setLink : String -> ActorId -> Actor -> Actor
setLink key value actor =
    { actor | links = Dict.insert key value actor.links }


{-| Get a given link. If link isn't set an empty string will be returned.
-}
link : String -> Actor -> Maybe ActorId
link key actor =
    Dict.get key actor.links



-- STAT


{-| Add a stat to an actor. A stat is a key and a integer value on any scale you like.
-}
setStat : String -> Int -> Actor -> Actor
setStat key value actor =
    { actor | stats = Dict.insert key value actor.stats }


{-| Get a given stat. If stat isn't set 0 will be returned.
-}
stat : String -> Actor -> Int
stat key actor =
    Dict.get key actor.stats
        |> Maybe.withDefault 0


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
increaseStat : String -> Int -> Actor -> Actor
increaseStat key delta actor =
    let
        current =
            Dict.get key actor.stats
                |> Maybe.withDefault 0
    in
    { actor | stats = Dict.insert key (current + delta) actor.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
decreaseStat : String -> Int -> Actor -> Actor
decreaseStat key delta actor =
    let
        current =
            Dict.get key actor.stats
                |> Maybe.withDefault 0
    in
    { actor | stats = Dict.insert key (current - delta) actor.stats }



-- SCRIPT


runScript : Verb -> Actor -> { a | actors : Dict ActorId Actor } -> List WorldChange
runScript verb target model =
    let
        context =
            { actors = model.actors
            }

        scripts =
            case target.scripts of
                Script scripts_ ->
                    scripts_

        changes =
            case verb of
                Look ->
                    scripts.lookAt target context

                Use ->
                    scripts.use target context

                UseWith otherId ->
                    let
                        other =
                            getSafe otherId model.actors
                    in
                    scripts.useWith target other context

                Talk ->
                    scripts.talkTo target context

                Walk ->
                    scripts.walkTo target context

                PickUp ->
                    scripts.pickUp target context

                Open ->
                    scripts.open target context

                Close ->
                    scripts.close target context
    in
    case target.roomId of
        Just roomId ->
            if roomId == Room.inventoryId then
                -- Do not approach an inventory item
                changes

            else
                -- Try to reach target and then consume verb changes
                ActorWalkTo heroId (absUsePosition target) True :: ActorSetDirection heroId target.useDirection :: changes

        Nothing ->
            changes


say : String -> WorldChange
say text =
    sayWithActor heroId text


sayWithActor : ActorId -> String -> WorldChange
sayWithActor actorId text =
    ActorSay actorId text True



-- RENDERING


render : Posix -> Float -> Actor -> Renderable
render time scaleFactor actor =
    let
        ( _, sprite ) =
            Zipper.current actor.sprites
    in
    case actor.atlas of
        Loaded texture ->
            Sprite.render actor.direction time scaleFactor actor.position actor.pivot sprite texture

        _ ->
            let
                position =
                    Vector2.toPoint actor.position
            in
            -- Display a fallback purple block when missing texture
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect position actor.hitBox.width actor.hitBox.height ]
                , renderLabel actor.id position
                ]


renderLabel : String -> Point -> Renderable
renderLabel text ( x, y ) =
    Canvas.text
        [ Text.font { size = 8, family = "system-ui, sans-serif" }
        , Settings.fill Color.darkBlue
        ]
        ( x, y - 4 )
        text


sceneScaling =
    4


renderBalloon : Actor -> Vec2 -> Html msg
renderBalloon actor translation =
    case actor.balloon of
        Balloon data ->
            let
                actorName =
                    if actor.id == heroId then
                        ""

                    else
                        actor.name ++ ": "

                position =
                    -- Put balloon a bit higher than actor
                    Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)

                p =
                    Vector2.sub position translation
                        |> Vector2.scale sceneScaling
            in
            H.div
                [ A.class "balloon"
                , A.style "top" (String.fromFloat p.y ++ "px")
                , A.style "left" (String.fromFloat p.x ++ "px")
                , A.style "color" (Color.toCssString actor.textColor)
                ]
                [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
                ]

        Silent ->
            H.text ""



-- QUERY/GET


findAt : Vec2 -> List Actor -> List Actor
findAt point actors =
    List.foldl
        (\actor found ->
            if actor.interactive && Geometry.isPointInside point (absHitBox actor) then
                actor :: found

            else
                found
        )
        []
        actors


get : ActorId -> Dict ActorId Actor -> Maybe Actor
get id actors =
    Dict.get id actors


{-| TODO Remove me. use Api.get instead
-}
getSafe : ActorId -> Dict ActorId Actor -> Actor
getSafe id actors =
    case Dict.get id actors of
        Just actor ->
            actor

        Nothing ->
            make "$actor-not-found" "Actor not found"


{-| Actor width and height using current sprite.
-}
dimensions : Actor -> { width : Float, height : Float }
dimensions actor =
    case actor.atlas of
        Loaded texture ->
            let
                ( _, sprite ) =
                    Zipper.current actor.sprites
            in
            case sprite of
                Animated anim ->
                    Texture.sprite (Tuple.first anim.frames) texture
                        |> Texture.dimensions

                Still frame _ ->
                    Texture.sprite frame texture
                        |> Texture.dimensions

        _ ->
            { width = 0, height = 0 }


{-| Check if actor is close enough to target
-}
isCloseTo : Vec2 -> Actor -> Bool
isCloseTo target actor =
    Vector2.distance (absPivot actor) target < 2.0


{-| Pixels/sec.
-}
walkSpeed : Vec2
walkSpeed =
    vec2 110 110


{-| Start moving actor to target position.
-}
walkTo : Vec2 -> Actor -> Actor
walkTo target actor =
    let
        -- Honor actor's pivot
        p =
            Vector2.sub target actor.pivot

        d =
            Vector2.direction p actor.position

        newIndex =
            Sprite.indexFromVector d + Sprite.walkIndex

        newSprites =
            Zipper.findFirst (\( index, _ ) -> index == newIndex) actor.sprites
                |> Maybe.withDefault actor.sprites

        data =
            { startingDir = d
            , target = p
            }
    in
    { actor
        | movement = Moving data
        , sprites = newSprites
        , direction = Vector2.toDirection d
    }


update : Float -> Actor -> ( Int, Actor )
update dt actor =
    let
        -- TODO Ugly as sin!
        ( runlock1, newActor ) =
            updateMovement dt actor

        ( runlock2, newActor2 ) =
            updateBalloon dt newActor
    in
    ( runlock1 + runlock2, newActor2 )


updateMovement : Float -> Actor -> ( Int, Actor )
updateMovement dt actor =
    case actor.movement of
        Moving data ->
            let
                d =
                    Vector2.direction data.target actor.position
            in
            if Vector2.dot data.startingDir d > 0 then
                -- Keep moving
                ( 0, moveTo dt data.startingDir actor )

            else
                -- Stop and figure out idle direction
                let
                    newIndex =
                        Sprite.indexFromVector data.startingDir

                    newSprites =
                        Zipper.findFirst (\( index, _ ) -> index == newIndex) actor.sprites
                            |> Maybe.withDefault actor.sprites
                in
                ( -1
                , { actor
                    | movement = Idle
                    , sprites = newSprites
                  }
                )

        Idle ->
            ( 0, actor )


updateBalloon : Float -> Actor -> ( Int, Actor )
updateBalloon dt actor =
    case actor.balloon of
        Balloon data ->
            let
                ( runLock, newBalloon ) =
                    if data.timeout > 0 then
                        ( 0, Balloon { data | timeout = data.timeout - dt } )

                    else
                        ( -1, Silent )
            in
            ( runLock, { actor | balloon = newBalloon } )

        Silent ->
            ( 0, actor )


{-| Move actor along direction at walkSpeed
-}
moveTo : Float -> Vec2 -> Actor -> Actor
moveTo dt direction actor =
    let
        v =
            Vector2.mul walkSpeed direction
    in
    { actor
        | position = Vector2.add actor.position (Vector2.scale dt v)
    }
