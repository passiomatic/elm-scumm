## PLAYER: Yourself
.fear=1
.bagsOfGoldCollected=0
.location=CAVE_ENTRANCE
.walking 
.verb=VERB_WALK

You are a mostly fearless explorer in search of gold.


## CAVE_ENTRANCE: Entrance to a cave
.location

This seems like a relatively safe place to be.


## CAVE: Dark cavern
.location
.dark

Caves are dark and scary, and habitats for two things: goblins and bags of gold.


## BAG_OF_GOLD: Bag of gold
.item
.can_pickup
.location=CAVE

This is what makes it all worthwhile.


## TORCH: Torch
.item
.can_pickup
.illumination=0
.location=CAVE_ENTRANCE

This is the go-to illumination solution for adventurers.


## LIGHTER: Pocket lighter
.item
.can_pickup
.illumination=2
.fuel=10
.location=PLAYER

You don't smoke, but it's useful to have a lighter on hand, though it's not much of a light source.


## GOBLIN: Sleepy goblin
.character
.sleeping
.location=CAVE

Big, green, ugly, and can't seem to keep his eyes open.


## VERB_WALK: Walk to
.verb

## VERB_LOOK: Look at
.verb

## VERB_TALK: Talk to
.verb

## VERB_USE: Use/grab
.verb