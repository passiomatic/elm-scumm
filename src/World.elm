module World exposing (..)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Artwork.Hero as Hero
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (Actor, ActorDef, ActorId, Room, RoomId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room
import Scripts.Api as Api
import Scripts.TestRoom as TestRoom
import Sprite exposing (Sprite(..))



-- TEXTURES


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    let
        roomTextures =
            Zipper.map (\r -> Texture.loadFromImageUrl r.artworkUrl (tagger r.artworkUrl)) rooms
                |> Zipper.toList

        actorTextures =
            Dict.map (\_ a -> Texture.loadFromImageUrl a.atlasUrl (tagger a.atlasUrl)) actors
                |> Dict.values
    in
    List.concat
        -- Built-in
        [ [ Texture.loadFromImageUrl Sprite.defaultTexture (tagger Sprite.defaultTexture)
          ]
        , actorTextures
        , roomTextures
        ]



-- ACTORS


actors : Dict ActorId Actor
actors =
    Dict.fromList
        [ 
          -- ( Actor.heroId
          -- , Actor.make Actor.heroId "The hero"
          --       -- @@BUG **must** be set to make camera working???
          --       |> Actor.setHitBox (Rect (vec2 2 0) 30 78)
          --       |> Actor.setPivot (vec2 15 78)
          --       |> Actor.setInteractive False
          --       |> Actor.setAtlasUrl Hero.url
          --       |> Actor.setSprites Hero.heroSprites
          -- )

        -- , ( "Bear"
        --   , Actor.make "Bear" "Matt the bear"
        --         |> Actor.setPosition (vec2 50 100)
        --         |> Actor.setHitBox (Rect (vec2 0 0) 27 20)
        --         |> Actor.setUsePosition (vec2 50 100)
        --         |> Actor.setUseDirection South
        --         |> Actor.setPivot (vec2 13.5 20)
        --         |> Actor.setDescription "How cute."
        --         |> Actor.addTag "item"
        --         |> Actor.setRoom startRoomId
        --         |> Actor.setAtlasUrl Items.url
        --         |> Actor.setSprites Items.bearSprites
        --         |> Actor.setScripts TestRoom.bearScript
        --   )
        -- , ( "Note"
        --   , Actor.make "Note" "Note"
        --         |> Actor.setPosition (vec2 90 100)
        --         |> Actor.setHitBox (Rect (vec2 0 0) 32 20)
        --         |> Actor.setUsePosition (vec2 90 100)
        --         |> Actor.setUseDirection South
        --         --|> Actor.setRoom Room.inventoryId
        --         |> Actor.setPivot (vec2 16 10)
        --         |> Actor.setDescription "Dear diary..."
        --         |> Actor.addTag "item"
        --         |> Actor.setRoom startRoomId
        --         |> Actor.setAtlasUrl Items.url
        --         |> Actor.setSprites Items.noteSprites
        --   )
        -- , ( "WallClock"
        --   , Actor.make "WallClock" "Wall clock"
        --         |> Actor.setPosition (vec2 90 8)
        --         |> Actor.setUsePosition (vec2 98 93)
        --         |> Actor.setUseDirection North
        --         |> Actor.setHitBox (Rect (vec2 0 0) 17 18)
        --         |> Actor.setDescription "It's the 1.56 pm"
        --         |> Actor.setRoom startRoomId
        --         |> Actor.setAtlasUrl Items.url
        --         |> Actor.setSprites Items.clockSprite
        --   )
        -- , ( "Door"
        --   , Actor.make "Door" "First door"
        --         |> Actor.setPosition (vec2 132 5)
        --         |> Actor.setUsePosition (vec2 152 84)
        --         |> Actor.setUseDirection North
        --         |> Actor.setLink "exitTo" "Door2"
        --         |> Actor.setHitBox (Rect (vec2 0 0) 38 72)
        --         |> Actor.setDescription "It's a door"
        --         |> Actor.setRoom startRoomId
        --         |> Actor.setAtlasUrl Items.url
        --         |> Actor.setSprites Items.doorSprites
        --         |> Actor.setScripts Shared.doorScript
        --   )
        -- , ( "Door2"
        --   , Actor.make "Door2" "Second door"
        --         |> Actor.setPosition (vec2 132 5)
        --         |> Actor.setUsePosition (vec2 152 84)
        --         |> Actor.setUseDirection North
        --         |> Actor.setLink "exitTo" "Door"
        --         |> Actor.setHitBox (Rect (vec2 0 0) 38 72)
        --         |> Actor.setDescription "It's a door"
        --         |> Actor.setRoom otherRoomId
        --         |> Actor.setAtlasUrl Items.url
        --         |> Actor.setSprites Items.doorSprites
        --         |> Actor.setScripts Shared.doorScript
        --   )
        ]


heroDef =
    { id = Actor.heroId
    , atlasUrl = Hero.url
    , sprites = Hero.heroSprites
    , script = Api.emptyScript
    }


actors2 : Dict ActorId ActorDef
actors2 =
    Dict.fromList
        [ ( heroDef.id
          , heroDef
          )
        , ( TestRoom.bearDef.id
          , TestRoom.bearDef
          )
        , ( TestRoom.noteDef.id
          , TestRoom.noteDef
          )
        , ( TestRoom.doorDef.id
          , TestRoom.doorDef
          )
        , ( TestRoom.wallClockDef.id
          , TestRoom.wallClockDef
          )
        , ( TestRoom.door2Def.id
          , TestRoom.door2Def
          )
        ]



-- ROOMS


otherRoomId =
    "TestRoom2"


testRoom2 =
    Room.make otherRoomId
        |> Room.setArtworkUrl "./art/TestRoom2.png"


rooms =
    Zipper.fromCons TestRoom.room [ testRoom2 ]
