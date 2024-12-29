# Programming tasks TO-DO 

## Engine

* ❓ Turn hitBox into `Maybe Rect` to may it clear what the purpose is?
* Migrate room.artworkUrl to Atlas
* Put back Atlas Error variant
* Actor.zOrder or zSort?
* Rename ActorSetDirection into something more specific: ActorSetIdleDirection ? 
* Get rid of Actor.make
* When you open a door script should open "the other door" too -> Perhaps makes sense to update the door actor in ChangeRoom
* Move sceneScaling into Model.sceneScaling
* Remove URL duplicates in World.actorTextures since the browser requires them multiple times!
* Use Room.overlay: Bool to manage temp. room management? 
* Make sure you run Room.enter for the room just restored from SaveGame
* At startup figure out a way to place hero into the initial room and run Room.enter - Perhaps split ChangeRoom into two sub-steps (ExitRoom and EnterRoom)
* Set Room.width and Room.height to artwork texture dimensions
* Move model `textures`/`Actor.atlasUrl` to `Actor.texture` (or `Actor.atlas`)  using a custom type `Atlas` = FromUrl String | Loaded Texture (use https://package.elm-lang.org/packages/joakin/elm-canvas/latest/Canvas-Texture#Source  )
* Consider converting Posix time into Float once-for-all 
* Check code for viewport *vertical* scrolling
* Add non-linear blind transition
* Add fade-in and fade-out fx
* Reset current verb after a failed "Use X with..." run? 
* Scale speed while scaling actors too  https://gamedev.stackexchange.com/questions/207346/changing-the-scale-of-a-character-and-speed-to-match-the-perspective-of-a-2d-bac
* Scale actor using its pivot as reference
* logError on transcript
* Consider renaming Actor.setBalloon to something more descriptive: attachBalloon? 
* Add `Actor.allowsScaling: Bool` to affect scaling actor in room or not
* Add elm-geometry to handle more complex operations. Port https://github.com/ianmackenzie/elm-geometry-linear-algebra-interop to alt-linear-algebra
* ⏱️ Consider to add `Model.hoveredActor: Maybe Actor` and to "cache" it 

## Editor 

* Press `del` to remove current selected actor 
* Allows to click on hero too (-> set a suitable hitBox)
* Add tag to actors
* Add link to actor
* Use dialog for the above operations https://www.lindsaykwardell.com/blog/native-dialog-in-elm
~ Move editor functions into Editor.elm