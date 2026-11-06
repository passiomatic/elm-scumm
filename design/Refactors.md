# Light refactors 

* Merge Game's `costumes` and `costumeSizes` field. We know both information at `Game.init` time and we should unify them into Custome type.
* Unify scene's ObjectKind with Actor.Kind

# Just renaming

* `Animation.animationCodec` -> `Animation.codec` and make a `costumeCodec` instead, since the latter isn't the main module type
* `Actor.place_at` -> `Actor.place`
* Motor.skipLine -> Motor.skipSayLine 

