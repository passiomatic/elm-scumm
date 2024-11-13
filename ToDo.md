## Programming tasks TO-DO 

* Make usePosition relative to Actor.position
* Avoid to click on hero or set an emptyHitBox? (see below)
* Turn hitBox into `Maybe Rect` to may it clear what the purpose is
√ Do not use Separate Actor.direction with usePosition - create another direction for that purpose
* Is Actor.zOrder really needed? 
√ Actor.atlas shoudl really be  Actor.atlasUrl and use the URL as id 
* Do not "walk to" if actor is already close to use position - Check if we really need this test
* Rename ActorSetDirection into something more specific: ActorSetIdleDirection ? 