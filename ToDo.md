# Programming tasks TO-DO 

## Engine

* ❓ Turn hitBox into `Maybe Rect` to may it clear what the purpose is?
* ❓ Is Actor.zOrder really needed? 
* Do not "walk to" if actor is already close to use position - Check if we really need this test - Blade checks for a distance > 2.0 px to start moving
* Rename ActorSetDirection into something more specific: ActorSetIdleDirection ? 
* Get rid of Actor.make
* When you open a door script should open "the other door" too -> Perhaps makes sense to update the door actor in ChangeRoom
* Move sceneScaling into Model.sceneScaling
* Remove URL duplicates in World.actorTextures since the browser requires them multiple times!
* Use Room.overlay: Bool to manage temp. room management? 
* Make sure you run Room.enter for the room just restored from SaveGame
* At startup figure out a way to place hero into the initial room and run Room.enter
* Set Room.width and Room.height to artwork texture dimensions
* Move model `textures`/`Actor.atlasUrl` to `Actor.texture` (or `Actor.atlas`)  using a custom type `Atlas` = FromUrl Source Loaded Texture (use https://package.elm-lang.org/packages/joakin/elm-canvas/latest/Canvas-Texture#Source  )
* Consider converting Posix time into Float once-for-all 
* Check code for viewport *vertical* scrolling
* Add non-linear blind transition
* Add fade-in and fade-out fx
* Reset current verb after a failed "Use X with..." run? 
* Scale speed while scaling actors too  https://gamedev.stackexchange.com/questions/207346/changing-the-scale-of-a-character-and-speed-to-match-the-perspective-of-a-2d-bac
* Scale actor using its pivot as reference
* Add `Actor.allowsScaling: Bool` to affect scaling actor in room or not
* ⏱️ Consider to add `Model.hoveredActor: Maybe Actor` and to "cache" it 

## Editor 

* Press `del` to remove current selected actor 
* Allows to click on hero too (-> set a suitable hitBox)
~ Move editor functions into Editor.elm

## Bugs

* 🐞 BUG: Put balloons in a queue so we can manage scripted dialogs between actors

### Possible fix

Add to world change with a `runMode: ...` to tell engine to *wait* for change consuption or get ready to run next script
                             
    ActorSay ActorId String Float               Sync+Async
    StartActorWalkTo ActorId Vec2               n/a
    ActorWalkingTo ActorWalkingData             Sync+Async
    ActorPickUp ActorId                         n/a
    ActorSetDirection ActorId Direction         n/a
    ActorSetSprite ActorId Int                  n/a
    ActorTagUpdate ActorId (Actor -> Actor)     n/a
    ChangeRoom ActorId ActorId                  n/a
    Error String                                n/a
    Wait Float                                  Sync Only
    WaitFor SignalId                            Sync Only
    FxBlinds*                                   Sync Only


Maybe using a "priotity queue" to dinamically varying world changes order of execution in Model.pendingChanges