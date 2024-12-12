# Programming tasks TO-DO 

## Engine

* At startup figure out a way to place hero into the initial room and run Room.enter
* ❓ Turn hitBox into `Maybe Rect` to may it clear what the purpose is?
* ❓ Is Actor.zOrder really needed? 
* Do not "walk to" if actor is already close to use position - Check if we really need this test
* Rename ActorSetDirection into something more specific: ActorSetIdleDirection ? 
* Get rid of Actor.make
* When you open a door script should open "the other door" too -> Perhaps makes sense to update the door actor in ChangeRoom
* Move sceneScaling into Model.sceneScaling
* Remove URL duplicates in World.actorTextures since the browser requires them multiple times!
* Use Room.overlay: Bool to manage temp. room management? 
* Consider to add `Model.hoveredActor: Actor` and to "cache" it 
* Prepend actor name before balloon text if actor != hero
~ Add Actor.icon: Maybe Frame and drop iconIndex
* Make sure you run Room.enter for the room just restored from SaveGame
* Set Room.width and Room.height to artwork texture dimensions
* Consider converting Posix time into Float once-for-all 
√ Add transcript logError, logWarning to API when something goes wrong (e.g. Actor.get returns not found)
√ 🐞 BUG: Moving while baloon is shown. This more generally wipes pending changes

## Editor 

~ Move editor functions into Editor.elm