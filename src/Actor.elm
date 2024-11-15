module Actor exposing
    ( Actor
    , ActorScript(..)
    , ActorWalkingData
    , Links
    , Stats
    , Tags
    , Verb(..)
    , WorldChange(..)
    , absHitBox
    , absPivot
    , absUsePosition
    , addTag
    , decreaseStat
    , defaultScripts
    , findAt
    , get
    , getMany
    , getSafe
    , hasTag
    , heroId
    , increaseStat
    , link
    , make
    , moveTo
    , placeIntoRoom
    , removeFromRoom
    , removeTag
    , render
    , runVerb
    , say
    , setAtlasUrl
    , setCloseScript
    , setDescription
    , setDirection
    , setHitBox
    , setInteractive
    , setLink
    , setLookAtScript
    , setOpenScript
    , setPivot
    , setPosition
    , setRoom
    , setScripts
    , setSprites
    , setStat
    , setUseDirection
    , setUsePosition
    , setUseScript
    , setWalkScript
    , stat
    , verbLabel
    )

{-| Actor type and helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Codec exposing (Codec, Error, Value)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room exposing (Room)
import Set exposing (Set)
import Sprite exposing (Sprite(..))
import Time exposing (Posix)


heroId =
    "HERO"


type alias ScriptContext =
    { -- @@TODO add relevent fields
    }


type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2
    , zOrder : Int
    , pivot : Vec2
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- @@TODO For doors this links to other doors
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    , atlasUrl : String
    , sprites : Zipper ( Int, Sprite )
    , scripts : ActorScript
    }


type ActorScript
    = ActorScript
        { walkTo : Actor -> ScriptContext -> List WorldChange
        , lookAt : Actor -> ScriptContext -> List WorldChange
        , use : Actor -> ScriptContext -> List WorldChange
        , useWith : Actor -> Actor -> ScriptContext -> List WorldChange
        , talkTo : Actor -> ScriptContext -> List WorldChange
        , pickUp : Actor -> ScriptContext -> List WorldChange
        , open : Actor -> ScriptContext -> List WorldChange
        , close : Actor -> ScriptContext -> List WorldChange
        }


-- type alias ActorDef =
--     { id : ActorId
--     , atlasUrl : String
--     , sprites : Zipper ( Int, Sprite )
--     , walkTo : Actor -> ScriptContext -> List WorldChange
--     , lookAt : Actor -> ScriptContext -> List WorldChange
--     , use : Actor -> ScriptContext -> List WorldChange
--     , useWith : Actor -> Actor -> ScriptContext -> List WorldChange
--     , talkTo : Actor -> ScriptContext -> List WorldChange
--     , pickUp : Actor -> ScriptContext -> List WorldChange
--     , open : Actor -> ScriptContext -> List WorldChange
--     , close : Actor -> ScriptContext -> List WorldChange
--     }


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


setAtlasUrl : String -> Actor -> Actor
setAtlasUrl url actor =
    { actor | atlasUrl = url }


setScripts : ActorScript -> Actor -> Actor
setScripts scripts actor =
    { actor | scripts = scripts }


setInteractive : Bool -> Actor -> Actor
setInteractive value actor =
    { actor | interactive = value }


removeFromRoom actor =
    { actor | roomId = Nothing }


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


placeIntoRoom : Vec2 -> Direction -> RoomId -> Actor -> Actor
placeIntoRoom position direction roomId actor =
    let
        spriteIndex =
            Direction.toInt direction

        newSprites =
            Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites
                |> Maybe.withDefault actor.sprites
    in
    { actor
        | roomId = Just roomId
        , sprites = newSprites
        , direction = direction
    }
        |> setPosition (Vector2.sub position actor.pivot)


make : ActorId -> String -> Actor
make id name =
    { id = id
    , name = name
    , position = Vector2.zero
    , zOrder = 1
    , pivot = Vector2.zero
    , direction = East
    , description = ""
    , hitBox = Rect Vector2.zero 0 0
    , usePosition = Vector2.zero
    , useDirection = East
    , tags = Set.empty
    , stats = Dict.empty
    , links = Dict.empty
    , visible = True
    , interactive = True
    , defaultVerb = LookAt
    , roomId = Nothing
    , atlasUrl = Sprite.defaultAtlas
    , sprites = Sprite.default
    , scripts = defaultScripts
    }


defaultScripts : ActorScript
defaultScripts =
    ActorScript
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


setLookAtScript : (Actor -> ScriptContext -> List WorldChange) -> ActorScript -> ActorScript
setLookAtScript fn (ActorScript script) =
    ActorScript { script | lookAt = fn }


setUseScript : (Actor -> ScriptContext -> List WorldChange) -> ActorScript -> ActorScript
setUseScript fn (ActorScript script) =
    ActorScript { script | use = fn }


setWalkScript : (Actor -> ScriptContext -> List WorldChange) -> ActorScript -> ActorScript
setWalkScript fn (ActorScript script) =
    ActorScript { script | walkTo = fn }


setOpenScript : (Actor -> ScriptContext -> List WorldChange) -> ActorScript -> ActorScript
setOpenScript fn (ActorScript script) =
    ActorScript { script | open = fn }


setCloseScript : (Actor -> ScriptContext -> List WorldChange) -> ActorScript -> ActorScript
setCloseScript fn (ActorScript script) =
    ActorScript { script | close = fn }


{-| "Tags" on an entity.

E.g.: "item", "edible", "poisonous", "SmithFamily", etc.

-}
type alias Tags =
    Set String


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


hasTag : String -> Actor -> Bool
hasTag value actor =
    Set.member value actor.tags


{-| "Links" on an actor.

E.g.: "locatedIn", "knows", "suspects", etc.

-}
type alias Links =
    Dict String ActorId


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


{-| "Stats" on an actor.

Examples: "health", "honor", "plotProgression", etc.

-}
type alias Stats =
    Dict String Int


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



-- VERBS


type Verb
    = WalkTo
    | LookAt
    | Use
      -- | UseWith ActorId
    | TalkTo
    | PickUp
    | Open
    | Close


verbLabel : Verb -> String
verbLabel verb =
    case verb of
        LookAt ->
            "Look at"

        WalkTo ->
            "Walk to"

        Use ->
            "Use"

        -- UseWith _ ->
        --     "Use with"
        TalkTo ->
            "Talk to"

        PickUp ->
            "Pick up"

        Open ->
            "Open"

        Close ->
            "Close"


{-| A render or world change triggered by actor game logic.

    OpenCurtains

    CloseCurtains

-}
type WorldChange
    = ActorSay ActorId String Float
    | StartActorWalkTo ActorId Vec2
    | ActorWalkingTo ActorWalkingData
    | ActorPickUp ActorId
    | ActorSetDirection ActorId Direction
    | ActorSetSprite ActorId Int
    | ActorTagUpdate ActorId (Actor -> Actor)
    | ChangeRoom ActorId ActorId
    | Wait Float


type alias ActorWalkingData =
    { movingActorId : ActorId

    -- , dir : Vec2
    , startingDir : Vec2
    , target : Vec2
    }


runVerb : Verb -> Room -> Actor -> { a | actors : Dict ActorId Actor } -> List WorldChange
runVerb verb room target model =
    let
        context =
            { -- actors = model.actors
              -- , currentRoom = room
            }

        scripts =
            case target.scripts of
                ActorScript scripts_ ->
                    scripts_

        changes =
            case verb of
                LookAt ->
                    scripts.lookAt target context

                Use ->
                    scripts.use target context

                -- UseWith otherId ->
                --     let
                --         other =
                --             get otherId model.actors
                --     in
                --     scripts.useWith actor other context
                TalkTo ->
                    scripts.talkTo target context

                WalkTo ->
                    scripts.walkTo target context

                PickUp ->
                    scripts.pickUp target context

                Open ->
                    scripts.open target context

                Close ->
                    scripts.close target context
    in
    -- Try to reach target and then consume verb changes
    StartActorWalkTo heroId target.usePosition :: ActorSetDirection heroId target.useDirection :: changes


say : String -> WorldChange
say text =
    sayWithActor heroId text


walkTo : Vec2 -> WorldChange
walkTo position =
    StartActorWalkTo heroId position


textSpeed =
    0.055


sayWithActor : ActorId -> String -> WorldChange
sayWithActor actorId text =
    let
        timeout =
            -- TODO count words not chars
            max 0.7 (toFloat (String.length text) * textSpeed)
    in
    ActorSay actorId text timeout


render : Posix -> Actor -> Dict String Texture -> Renderable
render time actor textures =
    let
        ( _, sprite ) =
            Zipper.current actor.sprites

        maybeTexture =
            Dict.get actor.atlasUrl textures
    in
    case maybeTexture of
        Just texture ->
            Sprite.render actor.direction time actor.position sprite texture

        Nothing ->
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
        [ Text.font { size = 8, family = "system-ui" }
        , Settings.fill Color.white
        ]
        ( x, y - 4 )
        text


findAt : Point -> List Actor -> List Actor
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


{-| TODO Remove me.
-}
getSafe : ActorId -> Dict ActorId Actor -> Actor
getSafe id actors =
    case Dict.get id actors of
        Just actor ->
            actor

        Nothing ->
            make "$actor-not-found" "Actor not found"


getMany : List ActorId -> Dict ActorId Actor -> List Actor
getMany ids actors =
    Dict.foldl
        (\id actor found ->
            if List.member id ids then
                actor :: found

            else
                found
        )
        []
        actors



-- MOVEMENT


{-| Pixels/sec.
-}
walkSpeed : Vec2
walkSpeed =
    vec2 110 110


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
