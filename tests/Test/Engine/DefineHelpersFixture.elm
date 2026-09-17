module Test.Engine.DefineHelpersFixture exposing (actorHelpersSource, systemHelpersSource)

{-| Hand-synced mirrors of `src/Game/ActorHelpers.zak`/`src/Game/
SystemHelpers.zak`'s own functional Zak code -- same shape as
`Test.Engine.BankFixture.json` (a real file's content, kept here as a
plain string since `elm-test` can't fetch/read the real `.zak` files at
test time the way `Main.elm`'s own `Engine.Assets.fetchText` does).
Doc-comment prose from the real files (the anchor-math hotspot
derivation, the `Bank.zak` naming divergences, the flattening/
default-verb open questions) isn't reproduced here -- tests only need the
functional behavior, not the design story; see the real files for that.

Every test that used to get `define_actor`/`define_scene`/`define_object`
"for free" via `Dict.union Engine.Natives.natives ...` (back when they
were `NativeZakExpr` entries seeded unconditionally into frame `0`) now
imports these two sources explicitly instead, via
`Zak.Interpreter.importSource`, mirroring exactly how `Boot.zak` itself
pulls them in for real.

**Keep this in sync by hand** if `ActorHelpers.zak`/`SystemHelpers.zak`
ever change their own functional Zak code (not their comments).
-}


actorHelpersSource : String
actorHelpersSource =
    """
    let _base_actor = {
        talkColor = function(self):
            if Table.member?(self, "talk_color"):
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
        if Table.member?(actor, "init") and type(actor.init) == "function":
            actor.init(actor)
        end
        return actor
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
    """
