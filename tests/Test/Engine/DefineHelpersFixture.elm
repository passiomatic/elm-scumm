module Test.Engine.DefineHelpersFixture exposing (actorHelpersSource, helpersSource, systemHelpersSource)

{-| Hand-synced mirrors of `Game/ActorHelpers.zak`/`Game/SystemHelpers.zak`/
`Game/Helpers.zak`'s own functional Zak code -- same shape as
`Test.Engine.BankFixture.json` (a real file's content, kept here as a
plain string since `elm-test` can't fetch/read the real `.zak` files at
test time the way `Main.elm`'s own `Engine.Assets.fetchText` does).
Doc-comment prose from the real files (the anchor-math hotspot
derivation, the `Bank.zak` naming divergences, the flattening/
default-verb open questions) isn't reproduced here -- tests only need the
functional behavior, not the design story; see the real files for that.
`helpersSource` is a trimmed slice, not the whole real file -- just
`point(x, y)`, the one thing `exec_sentence` (below) actually needs.

Every test that used to get `define_actor`/`define_scene`/`define_object`
"for free" via `Dict.union Engine.Natives.natives ...` (back when they
were `NativeZakExpr` entries seeded unconditionally into frame `0`) now
imports these sources explicitly instead, via
`Zak.Interpreter.importSource`, mirroring exactly how `Boot.zak` itself
pulls them in for real. `systemHelpersSource` also carries the click →
walk → verb-dispatch orchestration (`exec_sentence`/`_on_actor_arrived`/
`_call_verb`) that used to be Elm-side (`Engine.Actor.runScript`/
`resolvePendingVerb`/`dispatchVerb`) before it moved into `Game/
SystemHelpers.zak` for real.

**Keep this in sync by hand** if `ActorHelpers.zak`/`SystemHelpers.zak`/
`Helpers.zak` ever change their own functional Zak code (not their
comments).
-}


actorHelpersSource : String
actorHelpersSource =
    """
    let _base_actor = {
        talkColor = function(self):
            if Table.contains(self, "talk_color"):
                return self.talk_color
            end
            return "#ffffffff"
        end,
        enter = function(self): return nil end,
        exit = function(self): return nil end,
        hide_default_layers = function(self):
            Actor.hide_layer(self, "foil_hat")
            Actor.hide_layer(self, "pirate_hat")
            Actor.hide_layer(self, "splash")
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

    let define_actor = function(name, table):
        let actor = Table.clone(_base_actor)
        Table.each(table, function(key, value):
            Table.set(actor, key, value)
            return nil
        end)
        _create_actor(name, actor)
        actor.hide_default_layers(actor)
        Actor.set_hotspot(actor, { x = -18, y = -20 }, { x = 18, y = 50 })
        if Table.contains(actor, "init") and type(actor.init) == "function":
            actor.init(actor)
        end
        return actor
    end
    """


helpersSource : String
helpersSource =
    """
    let point = function(x, y):
        return { x=x, y=y }
    end
    """


systemHelpersSource : String
systemHelpersSource =
    """
    let define_scene = function(name, table):
        table._id = name
        _register_global(name, table)
        return table
    end

    let define_object = function(name, table):
        table._id = name
        return table
    end

    Thread.wait_while_walking = function(actor):
        Thread.wait_while(function(): return Actor.walking?(actor) end)
        return nil
    end

    Thread.wait_while_talking = function(actor):
        Thread.wait_while(function(): return Actor.talking?(actor) end)
        return nil
    end

    const MIN_USE_DIST = 5

    const VERB_NOT_CLOSE = ["verb_look_at"]

    let _on_object_clicked = function(verb, target, noun2):
        exec_sentence(verb, target, noun2)
        return nil
    end

    let exec_sentence = function(verb, target, noun2):
        Actor.current()._exec = { verb = verb, target = target, noun2 = noun2 }
        let use = Actor.use_position(target)
        Actor.walk_to(Actor.current(), point(use.x, use.y))
        return nil
    end

    let _on_actor_arrived = function(actor):
        let exec = Table.get_default(actor, "_exec", nil)
        if exec == nil:
            return nil
        end
        actor._exec = nil
        if not exec.target._interactive?:
            return nil
        end
        let use = Actor.use_position(exec.target)
        let dx = actor._position.x - use.x
        let dy = actor._position.y - use.y
        if not Array.contains(VERB_NOT_CLOSE, exec.verb) and Math.sqrt(dx * dx + dy * dy) > MIN_USE_DIST:
            Actor.say_line(actor, "I can't reach that.")
            return nil
        end
        Actor.face(actor, use.direction)
        _call_verb(exec.target, exec.verb, exec.noun2)
        return nil
    end

    let _call_verb = function(target, verb, noun2):
        let fn = Table.get_default(target, verb, nil)
        if fn == nil:
            Actor.say_line(Actor.current(), "Nothing happens.")
            return nil
        end
        if noun2 == nil:
            fn(target)
        else:
            fn(target, noun2)
        end
        return nil
    end
    """
