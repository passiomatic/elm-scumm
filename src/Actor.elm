module Actor exposing
    ( Actor
    , ActorScript(..)
    , ActorWalkingData
    , Links
    , Stats
    , Tags
    , Verb(..)
    , WorldChange(..)
    , addTag
    , decreaseStat
    , defaultScripts
    , findAt
    , get
    , getMany
    , hasTag
    , heroId
    , increaseStat
    , make
    , moveTo
    , placeIntoRoom
    , removeFromRoom
    , removeTag
    , render
    , resolveHitBox
    , resolvePivot
    , resolveUsePosition
    , runVerb
    , say
    , setAtlas
    , setCloseScript
    , setDescription
    , setDirection
    , setHitBox
    , setLink
    , setLookAtScript
    , setOpenScript
    , setPivot
    , setPosition
    , setRoom
    , setScripts
    , setSprites
    , setStat
    , setUsePosition
    , setUseScript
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


type alias VerbContext =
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
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    , atlas : String
    , sprites : Zipper ( Int, Sprite )
    , scripts : ActorScript
    }


type alias ActorSaveGame =
    { id : ActorId
    , name : String
    , position : Vec2
    , pivot : Vec2
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , visible : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    }


type ActorScript
    = ActorScript
        { walkTo : Actor -> VerbContext -> List WorldChange
        , lookAt : Actor -> VerbContext -> List WorldChange
        , use : Actor -> VerbContext -> List WorldChange
        , useWith : Actor -> Actor -> VerbContext -> List WorldChange
        , talkTo : Actor -> VerbContext -> List WorldChange
        , pickUp : Actor -> VerbContext -> List WorldChange
        , open : Actor -> VerbContext -> List WorldChange
        , close : Actor -> VerbContext -> List WorldChange
        }


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    { actor | position = position, usePosition = position }


setUsePosition : Vec2 -> Actor -> Actor
setUsePosition position actor =
    { actor | usePosition = position }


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


setAtlas : String -> Actor -> Actor
setAtlas atlas actor =
    { actor | atlas = atlas }


setScripts : ActorScript -> Actor -> Actor
setScripts scripts actor =
    { actor | scripts = scripts }



-- setSprite : Sprite -> Actor -> Actor
-- setSprite sprite actor =
--     { actor | sprites = Zipper.singleton ( 0, sprite ) }


removeFromRoom actor =
    { actor | roomId = Nothing }


resolveHitBox : Actor -> Rect
resolveHitBox actor =
    let
        rect =
            actor.hitBox
    in
    { rect | position = vec2 (actor.position.x + rect.position.x) (actor.position.y + rect.position.y) }


resolvePivot : Actor -> Vec2
resolvePivot actor =
    let
        p =
            actor.pivot
    in
    vec2 (actor.position.x + p.x) (actor.position.y + p.y)


resolveUsePosition =
    resolvePivot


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
        |> setPosition position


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
    , defaultVerb = LookAt
    , roomId = Nothing
    , atlas = Sprite.defaultAtlas
    , sprites = Sprite.default
    , scripts = defaultScripts
    }


defaultScripts : ActorScript
defaultScripts =
    ActorScript
        { walkTo = \target _ -> [ walkTo target.usePosition ]
        , lookAt = \target _ -> [ walkTo target.usePosition, say target.description ]
        , use = \target _ -> [ walkTo target.usePosition, say "It doesn't seem to work." ]
        , useWith = \_ _ _ -> [ say "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp =
            \target _ ->
                if hasTag "item" target then
                    [ walkTo target.usePosition
                    , say "Uhm, this might be useful later."
                    , ActorPickUp target.id
                    ]

                else
                    [ say "I cannot pick that up."
                    ]
        , open = \target _ -> [ walkTo target.usePosition, say "It doesn't seem to open." ]
        , close = \target _ -> [ walkTo target.usePosition, say "I cannot close that." ]
        }


setLookAtScript : (Actor -> VerbContext -> List WorldChange) -> ActorScript -> ActorScript
setLookAtScript fn (ActorScript script) =
    ActorScript { script | lookAt = fn }


setUseScript : (Actor -> VerbContext -> List WorldChange) -> ActorScript -> ActorScript
setUseScript fn (ActorScript script) =
    ActorScript { script | use = fn }


setOpenScript : (Actor -> VerbContext -> List WorldChange) -> ActorScript -> ActorScript
setOpenScript fn (ActorScript script) =
    ActorScript { script | open = fn }


setCloseScript : (Actor -> VerbContext -> List WorldChange) -> ActorScript -> ActorScript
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


{-| "Stats" on an actor.

Examples: "health", "honor", "plotProgression", "bars of gold", etc.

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

    | ActorStatUpdate ID a -> b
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
    | ChangeRoom ActorId RoomId


type alias ActorWalkingData =
    { movingActorId : ActorId

    -- , dir : Vec2
    , startingDir : Vec2
    , target : Vec2
    }


runVerb : Verb -> Room -> Actor -> { a | actors : Dict ActorId Actor } -> List WorldChange
runVerb verb room actor model =
    let
        context =
            { -- actors = model.actors
              -- , currentRoom = room
            }

        scripts =
            case actor.scripts of
                ActorScript scripts_ ->
                    scripts_
    in
    case verb of
        LookAt ->
            scripts.lookAt actor context

        Use ->
            scripts.use actor context

        -- UseWith otherId ->
        --     let
        --         other =
        --             get otherId model.actors
        --     in
        --     scripts.useWith actor other context
        TalkTo ->
            scripts.talkTo actor context

        WalkTo ->
            scripts.walkTo actor context

        PickUp ->
            scripts.pickUp actor context

        Open ->
            scripts.open actor context

        Close ->
            scripts.close actor context


say : String -> WorldChange
say text =
    sayWithActor heroId text


walkTo : Vec2 -> WorldChange
walkTo position =
    StartActorWalkTo heroId position



-- walkToWithActor : ActorId -> Vec2 -> WorldChange
-- walkToWithActor actorId position =
--     ActorWalkTo actorId position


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
            Dict.get actor.atlas textures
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
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect position 20 20 ]
                , renderLabel actor.id position
                ]


renderLabel : String -> Point -> Renderable
renderLabel text ( x, y ) =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Settings.fill Color.white
        ]
        ( x, y - 8 )
        text


findAt : Point -> List Actor -> List Actor
findAt point actors =
    List.foldl
        (\actor found ->
            if Geometry.isPointInside point (resolveHitBox actor) then
                actor :: found

            else
                found
        )
        []
        actors


{-| TODO Remove me.
-}
get : ActorId -> Dict ActorId Actor -> Actor
get id actors =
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



-- CODEC


codec : Codec ActorSaveGame
codec =
    Codec.object ActorSaveGame
        |> Codec.field "id" .id Codec.string
        |> Codec.field "name" .name Codec.string
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "pivot" .pivot Vector2.codec
        |> Codec.field "direction" .direction Direction.codec
        |> Codec.field "description" .description Codec.string
        |> Codec.field "tags" .tags (Codec.set Codec.string)
        |> Codec.field "links" .links (Codec.dict Codec.string)
        |> Codec.field "stats" .stats (Codec.dict Codec.int)
        |> Codec.field "hitBox" .hitBox rectCodec
        |> Codec.field "usePosition" .usePosition Vector2.codec
        --|> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "defaultVerb" .defaultVerb verbCodec
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.string)
        |> Codec.buildObject


verbCodec : Codec Verb
verbCodec =
    Codec.enum Codec.string
        [ ( "WalkTo", WalkTo )
        , ( "LookAt", LookAt )
        , ( "Use", Use )
        , ( "TalkTo", TalkTo )
        , ( "PickUp", PickUp )
        , ( "Open", Open )
        , ( "Close", Close )
        ]


rectCodec : Codec Rect
rectCodec =
    Codec.object Rect
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "width" .width Codec.float
        |> Codec.field "height" .height Codec.float
        |> Codec.buildObject
