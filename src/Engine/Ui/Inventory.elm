module Engine.Ui.Inventory exposing (Entry, Slot, entities, hitTest, layout)

{-| The on-screen inventory row: where each icon goes (`layout`), which
one is under the mouse (`hitTest`), and how to draw them (`entities`).

What's _in_ the inventory isn't decided here -- that lives in Zak
(`shared/InventoryHelpers.zak`); `Main.elm` asks for it every frame
(`Inventory.items`) and hands the answer to `layout` as `Entry`s. Items
are plain Zak tables, not engine actors, matching DeloresDev.

Everything here is in **screen pixels** (the scene wrapper's own physical
pixels, the same space `Mouse.Event.offsetPos` reports), not scene units:
the row is fixed to the screen, not the scene. The physical canvas is 720
px tall in every scene (180 × 4, 240 × 3), the same as DeloresDev's own
1280 × 720 UI space, so its 3× icon scale gives the same size here.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Color
import Engine.Sprite as Sprite
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Math.Matrix4 exposing (Mat4)
import WebGL exposing (Entity)
import WebGL.Texture exposing (Texture)
import Zak exposing (Value)


{-| One item as Zak reports it: the item's own table, and its resolved
icon frame name (in `SpriteSheets/Inventory.json`).
-}
type alias Entry =
    { item : Value
    , icon : String
    }


{-| One laid-out icon: `center` and `size` (scaled) in screen pixels.
-}
type alias Slot =
    { item : Value
    , icon : String
    , geometry : FrameGeometry
    , center : Vec2
    , size : Vec2
    }


{-| DeloresDev's own values: `imageScale(image, 3.0)`,
`SETTING(inventory_spacing)` (`point(10, 70)`), the 16 px minimum width
an icon takes in the row, and `INVENTORY_OFFSET`'s 50 px above the bottom
edge (`Scripts/Helpers/UIHelpers.dinky`, `Settings.dinky`). Ours, not
DeloresDev's: `hitTest` gives the icon's box that minimum in height too.
-}
iconScale : Float
iconScale =
    3


spacing : Vec2
spacing =
    vec2 10 70


minSize : Float
minSize =
    16


bottomOffset : Float
bottomOffset =
    50


{-| A port of real `expandInventory` (`UIHelpers.dinky:91-192`): icons in
pickup order, anchored at the bottom-right corner, each one to the left
of the previous (so the first item picked up is the rightmost), `spacing.x`
apart, wrapping upward by `spacing.y` into a new row when the next icon
wouldn't fit on screen.

One deliberate fix: the real wrap check runs _after_ placing an item and
uses _that_ item's width to guess whether the next one fits; this checks
the next icon's own width before placing it. An icon the sheet doesn't
have is skipped (the real `createInventoryImage` returns null, and the
loop `continue`s).

-}
layout : Float -> Float -> SpriteSheet -> List Entry -> List Slot
layout screenWidth screenHeight sheet entries =
    let
        rowStart =
            -spacing.x

        place entry ( x, row, slots ) =
            case SpriteSheet.frame entry.icon sheet of
                Nothing ->
                    ( x, row, slots )

                Just geometry ->
                    let
                        size =
                            Vector2.scale iconScale geometry.sourceSize

                        width =
                            max minSize size.x

                        ( x0, row0 ) =
                            if x < rowStart && x - width - spacing.x < -screenWidth then
                                ( rowStart, row + 1 )

                            else
                                ( x, row )

                        centerX =
                            x0 - width / 2

                        slot =
                            { item = entry.item
                            , icon = entry.icon
                            , geometry = geometry
                            , center = vec2 (screenWidth + centerX) (screenHeight - bottomOffset - toFloat row0 * spacing.y)
                            , size = size
                            }
                    in
                    ( centerX - width / 2 - spacing.x, row0, slot :: slots )

        ( _, _, placed ) =
            List.foldl place ( rowStart, 0, [] ) entries
    in
    List.reverse placed


{-| The slot whose icon box contains `point` (screen pixels), if any. The
box is at least 16 px each way, centered on the icon, so a tiny one
(the 1×1 `speck_of_dust_1`) can still be pointed at.
-}
hitTest : Vec2 -> List Slot -> Maybe Slot
hitTest point slots =
    let
        inside slot =
            abs (point.x - slot.center.x) <= max minSize slot.size.x / 2 && abs (point.y - slot.center.y) <= max minSize slot.size.y / 2
    in
    List.filter inside slots |> List.head


{-| One sprite per slot, via the same `Sprite.toEntity` actors use, in a
screen-pixel `projection` (camera fixed at the origin -- the row doesn't
scroll with the scene) and scaled 3× around each icon's own center. Lit
plain white: the scene's ambient light is for things _in_ the scene, not
the UI.
-}
entities : Mat4 -> Texture -> List Slot -> List Entity
entities projection atlas slots =
    List.map
        (\slot -> Sprite.toEntity projection (vec2 0 0) Color.white atlas slot.center slot.center iconScale False slot.geometry)
        slots
