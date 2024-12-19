module Scripts.BaseCorridor1 exposing (room)

import Room
import Scripts.Api exposing (..)
import Scripts.Shared exposing (..)
import WalkAreas


baseCorridor1Id = 
    "BaseCorridor1"


room =
    Room.make baseCorridor1Id
        |> Room.setArtworkUrl "./art/BaseCorridor1.png"
        |> Room.setWalkZone WalkAreas.walkBaseCorridor1