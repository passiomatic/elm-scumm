module Test.Engine.DefineHelpersFixture exposing (actorHelpersSource, doorHelpersSource, helpersSource, idleHelpersSource, inScene, inventoryHelpersSource, loadHelpers, soundHelpersSource, soundLengths, soundsSource, systemHelpersSource, testGame, verbHelpersSource, verbsSource, yackHelpersSource)

{-| Hand-synced mirrors of the Zak helpers every game shares -- `Shared/Helpers.zak`,
`SoundHelpers.zak`, `ActorHelpers.zak`, `VerbHelpers.zak`,
`SystemHelpers.zak`, `DoorHelpers.zak`, `YackHelpers.zak`,
`IdleHelpers.zak` and `InventoryHelpers.zak`, one source each: each file's code with its
comments left out. Same shape as `Test.Engine.BankFixture.json` (a real
file's content, kept here as a plain string since `elm-test` can't
fetch/read the real `.zak` files at test time the way `Main.elm`'s own
`Engine.Assets.fetchText` does).

`loadHelpers` runs them in `Boot.zak`'s order, with the game data they
read: `soundsSource`, a stand-in for `Delores/Sounds.zak` (see its own
doc), ahead of `SoundHelpers.zak`, and `verbsSource`, Delores's verb
lists, ahead of `VerbHelpers.zak`. Entering a scene stops the ambience and opening a
door and picking up an item play a sound, so a test that does any of
these needs `Engine.Natives.Sound.natives` in its world.

**Keep this in sync by hand** if one of those files changes its code
(not its comments).

-}

import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Boot as Boot
import Engine.Camera as Camera
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Rect as Rect
import Engine.Scene as Scene exposing (Scene, SceneId)
import Engine.Sound as Sound
import List.Zipper as Zipper exposing (Zipper)
import Zak exposing (World)


{-| The game a test world starts with: every scene `sceneData` lists,
with its id, the player in `TestScene`; their objects,
each in its scene, as the game holds every scene's objects before any
script runs, the objects scripts make numbered after them; and no
characters or costumes. The `Actor.*` natives act on
the actors in it, so a test that needs others puts them there first.
-}
testGame : Game
testGame =
    let
        scene data =
            let
                made =
                    Scene.make data.name
            in
            { made | id = data.id }

        game =
            Game.init (scenes (List.map scene sceneData)) (Camera.init { pixelScale = 4, size = vec2 320 180 }) Dict.empty Dict.empty

        objects =
            sceneData
                |> List.concatMap (\data -> List.map (\object -> ( object.id, Actor.setScene data.id object )) data.objects)
                |> Dict.fromList
    in
    { game
        | actors = objects
        , nextObjectId = Dict.keys objects |> List.maximum |> Maybe.map ((+) 1) |> Maybe.withDefault Actor.firstObjectId
    }


{-| The scenes as the game holds them, the player in `TestScene`.
-}
scenes : List Scene -> Zipper Scene
scenes list =
    case list of
        first :: rest ->
            Zipper.fromCons first rest
                |> Zipper.findFirst (\scene -> scene.name == "TestScene")
                |> Maybe.withDefault (Zipper.fromCons first rest)

        [] ->
            Zipper.singleton Scene.void


{-| These sounds, a second each.
-}
soundLengths : List String -> Sound.Lengths
soundLengths files =
    Dict.fromList (List.map (\file -> ( file, 1 )) files)


{-| `world` with the player in the scene with this id, as if it had just
been entered: what `Scene.current()` and `Scene.start_thread` go by.
-}
inScene : SceneId -> World Game -> World Game
inScene id =
    Zak.updateGame (\game -> { game | scenes = Scene.find id game.scenes |> Maybe.withDefault game.scenes })


{-| `world` with the helper sources run into it, in `Boot.zak`'s
order. A source that fails is a bug in this fixture, so it stops the
test run.
-}
loadHelpers : World game -> World game
loadHelpers world =
    List.foldl
        (\source result -> Result.andThen (Zak.run source >> Result.map Tuple.second) result)
        (Ok (Zak.setThreadOwner Boot.gameThreadsOwner world))
        [ helpersSource, soundsSource, soundHelpersSource, actorHelpersSource, verbsSource, verbHelpersSource, systemHelpersSource, doorHelpersSource, yackHelpersSource, idleHelpersSource, inventoryHelpersSource ]
        |> Result.mapError (Zak.errorToString "")
        |> (\result ->
                case result of
                    Ok loaded ->
                        loaded

                    Err message ->
                        Debug.todo ("DefineHelpersFixture failed to load: " ++ message)
           )


{-| The scenes `testGame` holds and their objects: scene ids in name order,
object ids from 3000, as the game numbers them. Only the scenes and
objects the tests actually define are listed.
-}
sceneData : List { name : String, id : SceneId, objects : List Actor }
sceneData =
    [ { name = "AStreet", id = 1, objects = [] }
    , { name = "Bank", id = 2, objects = [ Actor.object 3100 "radio" ] }
    , { name = "Diner", id = 3, objects = [ Actor.object 3000 "hotDog1", Actor.object 3001 "radio", Actor.spot 3002 "daveSpot1" Front ] }
    , { name = "MainStreet", id = 4, objects = [ Actor.trigger 3200 "fireHydrantTrigger" Rect.zero, Actor.trigger 3201 "gasOffTrigger" Rect.zero, Actor.trigger 3202 "cricketsArea1" Rect.zero, Actor.object 3203 "fireHydrant" ] }
    , { name = "TestScene", id = 5, objects = [] }
    ]


actorHelpersSource : String
actorHelpersSource =
    """
    let _base_actor = {
        _is_actor = true,
        talk_color = "#ffffff",
        hide_default_layers = function(self):
            Actor.hide_layer(self, "foil_hat")
            Actor.hide_layer(self, "pirate_hat")
            Actor.hide_layer(self, "splash")
            Actor.hide_layer(self, "blink")
            Actor.hide_layer(self, "eyes_left")
            Actor.hide_layer(self, "eyes_right")
            Actor.show_layer(self, "head1")
            Actor.hide_layer(self, "head2")
            Actor.hide_layer(self, "head3")
            Actor.hide_layer(self, "head4")
            Actor.hide_layer(self, "head5")
            Actor.hide_layer(self, "head6")
            return nil
        end
    }

    let is_actor = function(value):
        if not is_table(value):
            return false
        end
        return "_is_actor" in value
    end

    let define_actor = function(name, table):
        let actor = Table.merge(Table.clone(_base_actor), table)
        check_verbs(actor, name)
        Actor.define(name, actor, Table.get_default(actor, "default_costume"))
        actor.hide_default_layers(actor)
        Actor.set_hotspot(actor, { x = -18, y = -25 }, { x = 18, y = 45 })
        if Table.contains(actor, "init") and is_function(actor.init):
            actor.init(actor)
        end
        return actor
    end

    let stop_blinking = function(actor):
        if "_blink_thread" in actor:
            Thread.stop(actor._blink_thread)
            Table.remove(actor, "_blink_thread")
        end
        return nil
    end

    let start_blinking = function(actor):
        stop_blinking(actor)
        actor._blink_thread = Thread.start(function():
            Actor.hide_layer(actor, "blink")
            while true:
                Thread.wait_for(Random.number(3.0, 4.0))
                Actor.show_layer(actor, "blink")
                Thread.wait_for(0.25)
                Actor.hide_layer(actor, "blink")
            end
            return nil
        end)
        return nil
    end

    let actor_quick_reach = function(actor, reach):
        if Actor.is_walking(actor):
            return nil
        end
        let animation = nil
        if reach == REACH_LOW:
            animation = "reach_low"
        end
        if reach == REACH_MED:
            animation = "reach_med"
        end
        if reach == REACH_HIGH:
            animation = "reach_high"
        end
        if animation == nil:
            return nil
        end
        let current = {}
        current.thread = Thread.start(function():
            Actor.play_animation(actor, animation)
            Thread.wait_for(REACH_TIME)
            if not Actor.is_walking(actor):
                Actor.play_animation(actor, "stand")
            end
            if Table.get_default(actor, "_reach") == current:
                Table.remove(actor, "_reach")
            end
            return nil
        end)
        actor._reach = current
        return nil
    end

    let actor_stop_reach = function(actor):
        let current = Table.get_default(actor, "_reach")
        if current != nil:
            Thread.stop(current.thread)
            Table.remove(actor, "_reach")
            Actor.play_animation(actor, "stand")
        end
        return nil
    end

    let face_toward = function(actor, object):
        let from = Actor.position(actor)
        let to = Actor.position(object)
        let dx = to.x - from.x
        let dy = to.y - from.y
        if Math.abs(dy) > Math.abs(dx):
            if dy < 0:
                Actor.face(actor, BACK)
            else:
                Actor.face(actor, FRONT)
            end
        else:
            if dx > 0:
                Actor.face(actor, RIGHT)
            else:
                Actor.face(actor, LEFT)
            end
        end
        return nil
    end
    """


{-| Stands in for `Delores/Sounds.zak`: only the ids the other sources read,
as the plain paths `Sound.define` returns, so loading the helpers needs
no `Sound` natives.
-}
soundsSource : String
soundsSource =
    """
    const Sounds = {
        town_music = "music/town.mp3",
        vista_music = "music/vista.mp3",
        cityhall_music = "music/cityhall.mp3",
        quickiepal_music = "music/quickie_pal.mp3",
        bathroom_music = "music/bathroom.mp3",
        door_open = "objects/doors/door_open.mp3",
        door_close = "objects/doors/door_close.mp3",
        pickup = "objects/misc/pickup.mp3"
    }

    const MUSIC_POOLS = {
        town = [Sounds.town_music],
        quickiepal = [Sounds.quickiepal_music],
        bathroom = [Sounds.bathroom_music],
        cityhall = [Sounds.cityhall_music],
        vista = [Sounds.vista_music]
    }
    """


soundHelpersSource : String
soundHelpersSource =
    """
    let _music_sid = nil
    let _playing_pool = nil
    let _ambient_sid = nil
    let _ambient_sound = nil

    let start_music_pool = function(pool):
        if pool == _playing_pool:
            return nil
        end
        _music_sid = Sound.stop(_music_sid)
        _playing_pool = pool
        let tracks = Table.get_default(MUSIC_POOLS, pool)
        if tracks == nil:
            Debug.log_warning("Unknown music pool: %s", pool)
            return nil
        end
        _music_sid = Sound.loop_music(Random.pick(tracks))
        return nil
    end

    let _room_music_sid = nil

    let play_room_music = function(music):
        _music_sid = Sound.stop(_music_sid)
        _room_music_sid = Sound.stop(_room_music_sid)
        _room_music_sid = Sound.loop_music(music)
        return nil
    end

    let stop_room_music = function():
        _room_music_sid = Sound.stop(_room_music_sid)
        _resume_music_pool()
        return nil
    end

    let _resume_music_pool = function():
        if _music_sid == nil and _playing_pool != nil:
            let pool = _playing_pool
            _playing_pool = nil
            start_music_pool(pool)
        end
        return nil
    end

    let play_radio = function(radio):
        radio._radio_sid = Sound.stop(Table.get_default(radio, "_radio_sid"))
        if Actor.state(radio) == ON:
            _music_sid = Sound.stop(_music_sid)
            radio._radio_sid = Sound.loop_at(Sounds.kscum_music, radio)
        else:
            _resume_music_pool()
        end
        return nil
    end

    let leave_radio = function(radio):
        if Actor.state(radio) == ON:
            _resume_music_pool()
        end
        return nil
    end

    let start_ambient = function(sound):
        if sound == _ambient_sound:
            return nil
        end
        _ambient_sid = Sound.stop(_ambient_sid)
        _ambient_sound = sound
        _ambient_sid = Sound.loop_global(sound)
        return nil
    end

    let stop_ambient = function():
        _ambient_sid = Sound.stop(_ambient_sid)
        _ambient_sound = nil
        return nil
    end

    Thread.wait_while_sound = function(sound):
        Thread.wait_while(function(): return Sound.is_playing(sound) end)
        return nil
    end
    """


helpersSource : String
helpersSource =
    """
    Debug.assert(not ("merge" in Table), "Table.merge is in the stdlib now: remove this one")
    Table.merge = function(table, other):
        Table.each(other, function(key, value):
            Table.set(table, key, value)
            return nil
        end)
        return table
    end

    Debug.assert(not ("any" in Array), "Array.any is in the stdlib now: remove this one")
    Array.any = function(array, predicate):
        for element in array:
            if predicate(element):
                return true
            end
        end
        return false
    end

    Debug.assert(not ("find" in Array), "Array.find is in the stdlib now: remove this one")
    Array.find = function(array, predicate):
        for element in array:
            if predicate(element):
                return element
            end
        end
        return nil
    end

    Debug.assert(not ("distance" in Math), "Math.distance is in the stdlib now: remove this one")
    Math.distance = function(p1, p2):
        let dx = p1.x - p2.x
        let dy = p1.y - p2.y
        return Math.sqrt(dx * dx + dy * dy)
    end

    let error = function(message):
        Debug.assert(false, message)
    end

    let print = function(message):
        Debug.log(message)
    end

    let point = function(x, y):
        return { x=x, y=y }
    end

    let get_value = function(owner, value):
        if is_function(value):
            return value(owner)
        end
        return value
    end

    let once_checks = {}

    let once = function(key, thing, default = nil):
        if key in once_checks:
            return default
        end
        Table.set(once_checks, key, true)
        return thing
    end

    const BACK = "Back"
    const RIGHT = "Right"
    const FRONT = "Front"
    const LEFT = "Left"

    const FX_BLINDS_UP = "blinds_up"
    const FX_BLINDS_DOWN = "blinds_down"
    const FX_FADE_IN = "fade_in"
    const FX_FADE_OUT = "fade_out"

    const OPEN = "open"
    const CLOSED = "closed"
    const ON = "on"
    const OFF = "off"
    const GONE = "gone"
    const HERE = "here"

    const LINEAR = "linear"
    const EASE_IN = "ease_in"
    const EASE_OUT = "ease_out"
    const EASE_INOUT = "ease_inout"

    const FLASHBACK_ODDS = 0.95

    const REACH_TIME = 0.25
    const REACH_NONE = 0
    const REACH_LOW = 1
    const REACH_MED = 2
    const REACH_HIGH = 3

    const COLOR_NONE = "#00000000"
    const COLOR_BLACK = "#000000ff"
    const COLOR_WHITE = "#ffffffff"
    const COLOR_RED = "#ff0000ff"
    const COLOR_BROWN = "#805000ff"
    const COLOR_GREEN = "#00ff00ff"
    const COLOR_BLUE = "#0000ffff"
    const COLOR_YELLOW = "#ffff00ff"
    const COLOR_CYAN = "#00ffffff"
    const COLOR_PURPLE = "#ff00ffff"
    const COLOR_LIGHTGRAY = "#b0b0b0ff"
    const COLOR_GRAY = "#808080ff"
    const COLOR_ORANGE = "#ff8000ff"
    const COLOR_LIGHTPURPLE = "#ff80ffff"
    const COLOR_DARKRED = "#040000ff"
    const COLOR_DARKGREEN = "#004000ff"
    const COLOR_LIGHTGREEN = "#80ff80ff"
    const COLOR_DARKBLUE = "#000040ff"
    const COLOR_DARKGRAY = "#404040ff"
    """


systemHelpersSource : String
systemHelpersSource =
    """
    let define_scene = function(name, table):
        Scene.define(name, table)
        Table.each(table, function(_, value):
            if type(value) == "table" and "_key" in value:
                check_verbs(value, String.format("%s.%s", [name, value._key]))
            end
            return nil
        end)
        return table
    end

    let define_object = function(name, table):
        if "is_door" in table:
            let door = Table.merge(Table.clone(base_door), table)
            if "no_animation" in table:
                if not ("default_verb" in table):
                    door.default_verb = "verb_use"
                end
                if not ("initial_state" in table):
                    door.initial_state = "default"
                end
            end
            door._key = name
            return door
        end
        if "is_drawer" in table:
            let drawer = Table.merge(Table.clone(base_drawer), table)
            drawer._key = name
            return drawer
        end
        table._key = name
        return table
    end

    const MIN_USE_DIST = 5

    let _reach_for = function(actor, verb, target, noun2):
        if Array.contains(verb_no_reach, verb):
            return nil
        end
        let noun = nil
        if not in_inventory(target):
            noun = target
        else:
            if noun2 != nil and not in_inventory(noun2):
                noun = noun2
            end
        end
        if noun != nil:
            actor_quick_reach(actor, Table.get_default(noun, "reach", REACH_MED))
        end
        return nil
    end

    Input.on_hover = function(object):
        let name = get_value(object, Table.get_default(object, "name"))
        if name == nil:
            return nil
        end
        let verb = default_verb(object)
        if verb == nil:
            return nil
        end
        let desc = Table.get_default(object, String.format("%s_desc", [verb]))
        if desc != nil:
            return get_value(object, desc)
        end
        let label = Table.get_default(master_verb_names, verb, "")
        if label == "":
            return name
        end
        return String.format("%s %s", [label, name])
    end

    Input.on_click = function(target):
        let verb = default_verb(target)
        if verb != nil:
            exec_sentence(verb, target, nil)
        end
        return nil
    end

    Input.on_verb_chosen = function(target, verb):
        exec_sentence(verb, target, nil)
        return nil
    end

    let exec_sentence = function(verb, noun1, noun2):
        let actor = Actor.current()
        let place = _scene_noun(noun1, noun2)
        if place == nil:
            _call_verb(actor, noun1, verb, noun2)
            return nil
        end
        if Array.contains(verb_no_walk_to, verb):
            if verb != "verb_instant":
                face_toward(actor, place)
            end
            _call_verb(actor, noun1, verb, noun2)
            return nil
        end
        actor._exec = { verb = verb, noun1 = noun1, noun2 = noun2, walk_to = place }
        let use = Actor.use_position(place)
        Actor.walk_to(actor, point(use.x, use.y))
        return nil
    end

    let _scene_noun = function(noun1, noun2):
        if not in_inventory(noun1):
            return noun1
        end
        if noun2 != nil and not in_inventory(noun2):
            return noun2
        end
        return nil
    end

    Game.on_actor_arrived = function(actor):
        actor._arrived_time = Game.time()
        let exec = Table.get_default(actor, "_exec")
        if exec == nil:
            return nil
        end
        actor._exec = nil
        if not Actor.is_interactive(exec.walk_to):
            return nil
        end
        let use = Actor.use_position(exec.walk_to)
        if not Array.contains(verb_not_close, exec.verb) and Math.distance(Actor.position(actor), use) > MIN_USE_DIST:
            Actor.say_line(actor, "I can't reach that.")
            return nil
        end
        Actor.face(actor, use.direction)
        _call_verb(actor, exec.noun1, exec.verb, exec.noun2)
        return nil
    end

    Game.on_entered_scene = function(scene):
        let pool = Table.get_default(scene, "music_pool")
        if pool != nil:
            start_music_pool(pool)
        end
        let ambient = Table.get_default(scene, "ambient_sound")
        if ambient != nil:
            start_ambient(ambient)
        else:
            stop_ambient()
        end
        Game.save()
        return nil
    end

    Game.on_actor_entered = function(actor):
        actor._arrived_time = Game.time()
        start_blinking(actor)
        start_actor_idle(actor)
        return nil
    end

    Game.on_animation_triggered = function(actor, name):
        if name == "step":
            let sound = Table.get_default(actor, "footstep_sound")
            if sound != nil:
                Sound.play_at(Random.pick(sound), actor)
            end
        else:
            let handler = Table.get_default(actor, "trigger_sound")
            if handler != nil:
                handler(actor, name)
            end
        end
        return nil
    end

    let _call_verb = function(actor, noun1, verb, noun2):
        if noun2 != nil and not can(noun1, verb, noun2):
            return nil
        end
        _reach_for(actor, verb, noun1, noun2)
        let fn = Table.get_default(noun1, verb)
        if fn == nil:
            Debug.log_warning("_call_verb: %s has no %s", Table.get_default(noun1, "_key", "?"), verb)
            return nil
        end
        if noun2 == nil:
            fn(noun1)
        else:
            fn(noun1, noun2)
        end
        return nil
    end
    """


{-| `Delores/Verbs.zak`'s lists, which `VerbHelpers.zak` reads: the game's
own data, mirrored the same way.
-}
verbsSource : String
verbsSource =
    """
    const master_verb_list = [
        "verb_default", "verb_use", "verb_walk_to", "verb_look_at", "verb_look_in",
        "verb_look_at_far", "verb_examine", "verb_check", "verb_drop_in", "verb_leave",
        "verb_enter", "verb_read", "verb_unlock", "verb_kick", "verb_open",
        "verb_pry_open", "verb_close", "verb_fill", "verb_empty", "verb_take_photo",
        "verb_pick_up", "verb_take", "verb_talk_to", "verb_give_to", "verb_instant",
        "verb_flip", "verb_put_on", "verb_burn_in", "verb_dial", "verb_push",
        "verb_pull", "verb_pull_down", "verb_push_right", "verb_push_left", "verb_turn_on",
        "verb_turn_off", "verb_climb", "verb_spin", "verb_turn", "verb_flush",
        "verb_unlock_with", "verb_vandalize_with", "verb_smell", "verb_activate", "verb_jab_with",
        "verb_dissolve", "verb_loosen", "verb_tighten", "verb_show", "verb_take_from",
        "verb_scrape", "verb_toss", "verb_drink", "verb_lick", "verb_repair",
        "verb_eat", "verb_dance"
    ]

    const verb_use_with_list = [
        "verb_give_to", "verb_drop_in", "verb_take_photo", "verb_fill", "verb_empty",
        "verb_put_on", "verb_burn_in", "verb_unlock_with", "verb_vandalize_with",
        "verb_jab_with", "verb_dissolve", "verb_loosen", "verb_tighten", "verb_show",
        "verb_take_from", "verb_scrape", "verb_toss", "verb_repair"
    ]

    const master_verb_names = {
        verb_default = "NEVER SEEN",
        verb_walk_to = "Walk to",
        verb_look_at = "Look at",
        verb_use = "Use",
        verb_look_in = "Look in",
        verb_check = "Check",
        verb_look_at_far = "Look at",
        verb_examine = "Examine",
        verb_leave = "Leave",
        verb_enter = "Enter",
        verb_read = "Read",
        verb_talk_to = "Talk to",
        verb_unlock = "Unlock",
        verb_kick = "Kick",
        verb_open = "Open",
        verb_close = "Close",
        verb_pry_open = "Pry open",
        verb_pick_up = "Pick up",
        verb_take = "Take",
        verb_flip = "Flip",
        verb_dial = "Dial",
        verb_push = "Push",
        verb_pull = "Pull",
        verb_pull_down = "Pull down",
        verb_push_right = "Push right",
        verb_push_left = "Push left",
        verb_turn_on = "Turn on",
        verb_turn_off = "Turn off",
        verb_climb = "Climb",
        verb_spin = "Spin",
        verb_turn = "Turn",
        verb_flush = "Flush",
        verb_smell = "Smell",
        verb_activate = "Activate",
        verb_drink = "Drink",
        verb_lick = "Lick",
        verb_eat = "Eat",
        verb_dance = "Dance",
        verb_instant = "",
        verb_take_from = "Give to $NOUN1$",
        verb_give_to = "Give to $NOUN2$",
        verb_burn_in = "Burn $NOUN1$ in $NOUN2$",
        verb_drop_in = "Drop in $NOUN2$",
        verb_fill = "Fill $NOUN2$",
        verb_empty = "Empty $NOUN2$ in $NOUN1$",
        verb_take_photo = "Take photo of $NOUN2$",
        verb_put_on = "Put $NOUN1$ on $NOUN2$",
        verb_unlock_with = "Unlock $NOUN1$ with $NOUN2$",
        verb_vandalize_with = "Vandalize $NOUN1$ with $NOUN2$",
        verb_jab_with = "Jab $NOUN2$ with $NOUN1$",
        verb_dissolve = "Dissolve poster glue with $NOUN2$",
        verb_loosen = "Loosen $NOUN1$ with $NOUN2$",
        verb_tighten = "Tighten $NOUN1$ with $NOUN2$",
        verb_show = "Show $NOUN1$ the $NOUN2$",
        verb_scrape = "Scrape $NOUN1$ with $NOUN2$",
        verb_toss = "Toss $NOUN1$ in $NOUN2$",
        verb_repair = "Repair $NOUN1$ with $NOUN2$"
    }

    const verb_not_close = ["verb_look_at"]

    const verb_no_walk_to = ["verb_look_at_far", "verb_take_photo", "verb_instant", "verb_dance"]

    const verb_no_reach = [
        "verb_look_at_far", "verb_take_photo", "verb_instant", "verb_walk_to",
        "verb_look_at", "verb_look_in", "verb_examine", "verb_dial", "verb_talk_to",
        "verb_climb", "verb_smell", "verb_read", "verb_kick", "verb_dance", "verb_fill"
    ]

    const default_verb_chain = [
        "verb_look_at", "verb_examine", "verb_read", "verb_look_at_far",
        "verb_instant", "verb_walk_to"
    ]
    """


verbHelpersSource : String
verbHelpersSource =
    """
    let check_verbs = function(object, label):
        let verbs = []
        Table.each(object, function(key, value):
            if String.starts_with(key, "can_"):
                let verb = String.format("verb_%s", [String.slice(key, 4)])
                if not (verb in master_verb_list):
                    Debug.log_warning("%s: %s guards %s, which isn't in master_verb_list", label, key, verb)
                end
                return nil
            end
            if not String.starts_with(key, "verb_") or String.ends_with(key, "_text") or String.ends_with(key, "_desc"):
                return nil
            end
            if not (key in master_verb_list):
                Debug.log_warning("%s: verb %s isn't in master_verb_list", label, key)
            end
            Array.push(verbs, key)
            return nil
        end)
        if Array.is_empty(verbs):
            return nil
        end
        let default_verb = Table.get_default(object, "default_verb")
        if default_verb == nil:
            if not Array.any(default_verb_chain, function(verb): return verb in verbs end):
                Debug.log_warning("%s has no default_verb, verb_instant, verb_walk_to, verb_look_at, verb_examine, or verb_read.", label)
            end
        end
        if is_string(default_verb) and not (default_verb in verbs):
            Debug.log_warning("Default verb for %s must be a defined verb.", label)
        end
        return nil
    end

    let can = function(object, verb, other = nil):
        if not is_function(Table.get_default(object, verb)):
            return false
        end
        let ok = can_function(object, verb)
        return ok == nil or ok(object, other)
    end

    let can_function = function(object, verb):
        return Table.get_default(object, String.format("can_%s", [String.slice(verb, 5)]))
    end

    let default_verb = function(object):
        let verb = Table.get_default(object, "default_verb")
        if verb == nil:
            verb = Array.find(default_verb_chain, function(candidate):
                return is_function(Table.get_default(object, candidate))
            end)
        end
        if verb == nil or not can(object, verb):
            return nil
        end
        return verb
    end

    let replace_object_item = function(template, noun1, noun2):
        let text = template
        if noun1 != nil:
            text = String.replace(text, "$NOUN1$", get_value(noun1, Table.get_default(noun1, "name", "")))
        end
        if noun2 != nil:
            text = String.replace(text, "$NOUN2$", get_value(noun2, Table.get_default(noun2, "name", "")))
        end
        return text
    end

    Input.verb_menu = function(object):
        let rows = []
        for verb in master_verb_list:
            if not Array.contains(verb_use_with_list, verb) and can(object, verb):
                let text = Table.get_default(object, String.format("%s_text", [verb]))
                let label = Table.get_default(master_verb_names, verb, "")
                if text != nil:
                    label = get_value(object, text)
                end
                Array.push(rows, { verb = verb, label = label })
            end
        end
        return rows
    end
    """


doorHelpersSource : String
doorHelpersSource =
    """
    let base_door = {
        initial_state = CLOSED,
        default_verb = "verb_open",
        autoclose = true,
        verb_open = function(self, noun2 = nil):
            if Actor.state(self) != OPEN:
                if not ("no_animation" in self):
                    set_door_state(self, OPEN)
                end
                let to = _to_door(self)
                if to != nil:
                    if not ("no_animation" in to):
                        set_door_state(to, OPEN)
                    end
                    to.default_verb = "verb_use"
                end
                Sound.play(_door_sound(self, "open", Sounds.door_open))
            end
            self.default_verb = "verb_use"
            return nil
        end,
        verb_close = function(self, noun2 = nil):
            if Actor.state(self) != CLOSED:
                if not ("no_animation" in self):
                    set_door_state(self, CLOSED)
                end
                let to = _to_door(self)
                if to != nil:
                    if "no_animation" in to:
                        to.default_verb = "verb_use"
                    else:
                        set_door_state(to, CLOSED)
                        to.default_verb = "verb_open"
                    end
                end
                Sound.play(_door_sound(self, "close", Sounds.door_close))
            end
            if "no_animation" in self:
                self.default_verb = "verb_use"
            else:
                self.default_verb = "verb_open"
            end
            return nil
        end,
        verb_use = function(self, noun2 = nil):
            let to = _to_door(self)
            if (Actor.state(self) == OPEN or "no_animation" in self) and to != nil:
                exit_scene_from_door(self, to)
            end
            return nil
        end,
        can_open = function(self, noun2 = nil): return Actor.state(self) != OPEN and not ("no_animation" in self) end,
        can_close = function(self, noun2 = nil): return Actor.state(self) == OPEN and not ("no_animation" in self) end,
        can_use = function(self, noun2 = nil): return Actor.state(self) == OPEN or "no_animation" in self end
    }

    let set_door_state = function(door, state, instant = false):
        Actor.set_state(door, state, instant)
        if "state_change" in door:
            door.state_change(door)
        end
        return nil
    end

    let _door_sound = function(door, which, default):
        let sounds = Table.get_default(door, "door_sound")
        if sounds == nil:
            return default
        end
        return Table.get_default(sounds, which, default)
    end

    let _to_door = function(door):
        let to = Table.get_default(door, "to_door")
        if is_function(to):
            return to()
        end
        return to
    end

    let door_trigger = function(name, door):
        return define_object(name, {
            trigger_enter = function(self, actor):
                let opened = door()
                opened.verb_open(opened)
                return nil
            end,
            trigger_leave = function(self, actor):
                let closed = door()
                closed.verb_close(closed)
                return nil
            end
        })
    end

    let exit_scene_from_door = function(from, to):
        let no_animation = "no_animation" in to
        if "verb_open" in to and not no_animation:
            set_door_state(to, OPEN, true)
        end
        Scene.enter_from(to)
        let entered = Table.get_default(to, "entered_using")
        if entered != nil:
            entered(to)
        else:
            Actor.walk_forward(Actor.current(), Table.get_default(to, "walk_forward", 4))
        end
        if Table.get_default(to, "autoclose", false):
            if no_animation:
                to.default_verb = "verb_use"
            else:
                to.default_verb = "verb_open"
            end
            Scene.start_thread(function():
                Thread.wait_for(0.1)
                to.verb_close(to)
            end)
        end
        return nil
    end

    let base_drawer = {
        name = "drawer",
        initial_state = CLOSED,
        default_verb = "verb_open",
        verb_open = function(self, noun2 = nil):
            if Actor.state(self) != OPEN:
                Actor.set_state(self, OPEN)
                Sound.play(Sounds.drawer_open)
            end
            _drawer_default_verb(self, "verb_close")
            return nil
        end,
        verb_close = function(self, noun2 = nil):
            if Actor.state(self) != CLOSED:
                Actor.set_state(self, CLOSED)
                Sound.play(Sounds.drawer_close)
            end
            _drawer_default_verb(self, "verb_open")
            return nil
        end,
        verb_look_at = function(self):
            Actor.say_line(Actor.current(), "It's just a drawer.")
            return nil
        end,
        can_look_in = function(self, noun2 = nil): return Actor.state(self) == OPEN end,
        can_look_at = function(self, noun2 = nil): return Actor.state(self) != OPEN end,
        can_open = function(self, noun2 = nil): return Actor.state(self) != OPEN end,
        can_close = function(self, noun2 = nil): return Actor.state(self) == OPEN end
    }

    let _drawer_default_verb = function(drawer, verb):
        if drawer.default_verb == "verb_open" or drawer.default_verb == "verb_close":
            drawer.default_verb = verb
        end
        return nil
    end
    """


yackHelpersSource : String
yackHelpersSource =
    """
    let _no_yack_face = function(actor):
        return "no_yack_face" in actor and get_value(actor, actor.no_yack_face)
    end

    Game.on_yack_started = function(actor, other):
        let scene = Scene.current()
        if Actor.in_scene(actor, scene) and Actor.in_scene(other, scene):
            if not _no_yack_face(actor):
                face_toward(actor, other)
            end
            if not _no_yack_face(other):
                face_toward(other, actor)
            end
        end
        return nil
    end

    Game.on_yack_ended = function(actor, other):
        for who in [actor, other]:
            if "end_yack" in who:
                who.end_yack(who)
            end
        end
        return nil
    end
    """


idleHelpersSource : String
idleHelpersSource =
    """
    let actor_eyes_look = function(actor, direction):
        if direction == RIGHT:
            Actor.hide_layer(actor, "eyes_left")
            Actor.show_layer(actor, "eyes_right")
        end
        if direction == LEFT:
            Actor.show_layer(actor, "eyes_left")
            Actor.hide_layer(actor, "eyes_right")
        end
        if direction == FRONT:
            Actor.hide_layer(actor, "eyes_left")
            Actor.hide_layer(actor, "eyes_right")
        end
        return nil
    end

    let stop_actor_idle = function(actor):
        if "_idle_thread" in actor:
            Thread.stop(actor._idle_thread)
            Table.remove(actor, "_idle_thread")
        end
        return nil
    end

    let start_actor_idle = function(actor):
        stop_actor_idle(actor)
        if not ("idle_animations" in actor) or not Actor.in_scene(actor, Scene.current()):
            return nil
        end
        let time = actor.idle_time / 2
        actor._idle_thread = Thread.start(function():
            while true:
                Thread.wait_for(Random.number(time * 0.75, time * 1.25))
                if _can_idle(actor, time):
                    actor_eyes_look(actor, Random.pick([FRONT, RIGHT, LEFT]))
                    Thread.wait_for(Random.number(time * 0.75, time * 1.25))
                    if _can_idle(actor, time) and not Actor.is_walking(actor) and not ("on_ladder" in actor):
                        if Actor.facing(actor) == FRONT:
                            Actor.play_animation(actor, Random.pick(actor.idle_animations))
                        end
                        actor_eyes_look(actor, Random.pick([FRONT, RIGHT, LEFT]))
                    end
                end
            end
            return nil
        end)
        return nil
    end

    let _can_idle = function(actor, time):
        if Game.time() < Table.get_default(actor, "_arrived_time", 0) + time:
            return false
        end
        return not Actor.is_talking(actor) and not Game.is_input_off()
    end
    """


inventoryHelpersSource : String
inventoryHelpersSource =
    """
    const inventory = {}

    const _inventory_names = []

    let define_inventory = function(name, table):
        if not Table.contains(table, "icon"):
            error(String.format("Inventory %s has no 'icon' defined", [name]))
        end
        if Array.contains(_inventory_names, name):
            error(String.format("Inventory %s already defined.", [name]))
        end
        Array.push(_inventory_names, name)
        table._key = name
        table.is_inventory = true
        check_verbs(table, String.format("Items.%s", [name]))
        return table
    end

    let get_inventory = function(actor):
        if not Table.contains(inventory, actor._key):
            Table.set(inventory, actor._key, [])
        end
        return Table.get(inventory, actor._key)
    end

    let set_inventory = function(actor, items):
        Table.set(inventory, actor._key, items)
        return nil
    end

    let in_inventory = function(object, actor = nil):
        if actor == nil:
            actor = Actor.current()
        end
        return Array.contains(get_inventory(actor), object)
    end

    let pickup_object = function(object, actor = nil, silent = false):
        if actor == nil:
            actor = Actor.current()
        end
        if not ("is_inventory" in object):
            Debug.log_warning("pickup_object: %s is not an inventory item", Table.get_default(object, "_key", "?"))
            return nil
        end
        if not in_inventory(object, actor):
            Array.push(get_inventory(actor), object)
        end
        if not silent:
            Sound.play(Sounds.pickup)
        end
        return nil
    end

    let remove_inventory = function(object, actor = nil):
        if actor == nil:
            actor = Actor.current()
        end
        Array.remove(get_inventory(actor), object)
        return nil
    end

    let _can_use_with = function(owner, verb, other):
        if not is_function(Table.get_default(owner, verb)):
            return false
        end
        let ok = can_function(owner, verb)
        return ok != nil and ok(owner, other)
    end

    let _use_with_sentence = function(verb, noun1, noun2):
        let label = replace_object_item(Table.get_default(master_verb_names, verb, ""), noun1, noun2)
        return { verb = verb, noun1 = noun1, noun2 = noun2, label = label }
    end

    let _drop_sentence = function(item, target):
        for verb in verb_use_with_list:
            let sentence = nil
            if _can_use_with(target, verb, item):
                sentence = _use_with_sentence(verb, target, item)
            else:
                if _can_use_with(item, verb, target):
                    sentence = _use_with_sentence(verb, item, target)
                end
            end
            if sentence != nil:
                if is_function(Table.get_default(target, verb)):
                    sentence.noun1 = target
                    sentence.noun2 = item
                end
                return sentence
            end
        end
        return nil
    end

    Inventory.items = function(actor):
        return Array.map(get_inventory(actor), function(item):
            return { item = item, icon = get_value(item, item.icon) }
        end)
    end

    Inventory.on_drag = function(item, target):
        let sentence = _drop_sentence(item, target)
        if sentence == nil:
            return nil
        end
        return sentence.label
    end

    Inventory.on_drop = function(item, target):
        let sentence = _drop_sentence(item, target)
        if sentence != nil:
            exec_sentence(sentence.verb, sentence.noun1, sentence.noun2)
        end
        return nil
    end
    """
