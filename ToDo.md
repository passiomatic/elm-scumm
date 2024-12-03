## Programming tasks TO-DO 

* 🐞 BUG: Moving while baloon is shown. This more generally wipes pending changes
* 🐞 BUG: Take current viewport offset into account when rendering Balloon
* Make usePosition relative to Actor.position
* At starup figure out a way to place hero into the initial room and run Room.enter
* Turn hitBox into `Maybe Rect` to may it clear what the purpose is?
* Is Actor.zOrder really needed? 
* Do not "walk to" if actor is already close to use position - Check if we really need this test
* Rename ActorSetDirection into something more specific: ActorSetIdleDirection ? 
* Get rid of Actor.make
* When you open a door script should open "the other door" too -> Perhaps makes sense to update the door actor in ChangeRoom
* Move editor functions into Editor.elm
* Move sceneScaling into Model.sceneScaling
* Remove URL duplicates in World.actorTextures since the browser requires them!
* Use Room.overlay: Bool to manage temp. room management? 
* Consider to add `Model.hoveredActor: Actor` and to "cache" it 
* Prepend actor name before balloon text if actor != hero
* Set new position for inventory items on pick up
* Add Actor.icon: Maybe Frame and drop iconIndex
√ Finaly impl. "Use X with Y..." scenario
X What if the inventory is a Room.overlay???
√ Trigger Actor.defaultVerb with inventory items too - Perhaps post-pone this when we render inventory in canvas 
√ Avoid to click on hero or set an emptyHitBox? (see below)