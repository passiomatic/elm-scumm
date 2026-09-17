# Programming tasks TO-DO 

## Engine

* ❓ Turn hitBox into `Maybe Rect` to may it clear what the purpose is?
* ❓ type Actor.kind =Actor | Prop | Trigger touchData  to group "visible" and "interactive" booleans 
* Set Room.width and Room.height to artwork texture dimensions
* Use Actor.depthSort to resolve clicking on overlapping actors
* Get rid of Actor.make
* When you open a door script should open "the other door" too -> Perhaps makes sense to update the door actor in ChangeRoom
* Move sceneScaling into Model.sceneScaling
* Make sure you run Room.enter for the room just restored from SaveGame
* Consider converting Posix time into Float once-for-all 
* Reset current verb after a failed "Use X with..." run? 
* Scale speed while scaling actors too  https://gamedev.stackexchange.com/questions/207346/changing-the-scale-of-a-character-and-speed-to-match-the-perspective-of-a-2d-bac
* Add fade-in and fade-out fx
* ⏱️ Consider to add `Model.hoveredActor: Maybe Actor` and to "cache" it 

## Editor 

* Press `del` to remove current selected actor 
* Use dialog for the above operations https://www.lindsaykwardell.com/blog/native-dialog-in-elm
