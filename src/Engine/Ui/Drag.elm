module Engine.Ui.Drag exposing (Drag, Release(..), dragged, move, none, press, release, threshold)

{-| A left press on an inventory item, and the drag it can turn into: the
input side of a two-object verb ("Give bottle to Leonard",
`design/Verb System.md`).

As in DeloresDev, only an item waits for the release: a press on a scene
object or the floor acts at once (`_clickedDownAt`), since only an item
can be dragged. Pressing an item and letting go where it was pressed is a
click (`BUTTON_EVENT_UP`); moving it more than `threshold` first makes it
a drag (`BUTTON_EVENT_DRAG`), and letting go then is a drop
(`BUTTON_EVENT_DROP`).

`a` is what was pressed (`Main` uses the item's `Engine.Ui.Inventory.Slot`);
positions are screen pixels.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)


type Drag a
    = Idle
    | Pressed a Vec2
    | Dragging a Vec2


{-| How the left button came back up.
-}
type Release a
    = Clicked a
    | Dropped a Vec2
    | NoRelease


none : Drag a
none =
    Idle


{-| How far (screen pixels) a pressed item has to move before it's
dragged, so a slightly shaky click stays a click. DeloresDev's engine
isn't public; this is a guess.
-}
threshold : Float
threshold =
    4


{-| The left button went down on `pressed`, at `at`.
-}
press : a -> Vec2 -> Drag a
press pressed at =
    Pressed pressed at


{-| The mouse moved to `at`: a press becomes a drag once it's moved more
than `threshold` from where it started, and a drag follows the mouse.
-}
move : Vec2 -> Drag a -> Drag a
move at drag =
    case drag of
        Idle ->
            Idle

        Pressed pressed from ->
            if Vector2.distance from at > threshold then
                Dragging pressed at

            else
                drag

        Dragging pressed _ ->
            Dragging pressed at


{-| The left button came up: a press that never became a drag is a click,
a drag is a drop where the mouse last was.
-}
release : Drag a -> Release a
release drag =
    case drag of
        Idle ->
            NoRelease

        Pressed pressed _ ->
            Clicked pressed

        Dragging pressed at ->
            Dropped pressed at


{-| What's being dragged, and where the mouse is, while a drag is on.
-}
dragged : Drag a -> Maybe ( a, Vec2 )
dragged drag =
    case drag of
        Dragging pressed at ->
            Just ( pressed, at )

        _ ->
            Nothing
