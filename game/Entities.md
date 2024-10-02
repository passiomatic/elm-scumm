## PLAYER: Yourself
.fear=1
.bagsOfGoldCollected=0
.location=CAVE_ENTRANCE
.walking 
.verb=VERB_WALK

## CAVE_ENTRANCE: Entrance to a cave
.location

## CAVE: Dark cavern
.location
.dark

## BAG_OF_GOLD: Bag of gold
.item
.can_pickup
.location=CAVE

## TORCH: Torch
.item
.can_pickup
.illumination=0
.location=CAVE_ENTRANCE

## LIGHTER: Pocket lighter
.item
.can_pickup
.illumination=2
.fuel=10
.location=PLAYER

## GOBLIN: Sleepy goblin
.character
.sleeping
.location=CAVE

## VERB_WALK: Walk to
.verb

## VERB_LOOK: Look at
.verb

## VERB_TALK: Talk to
.verb

## VERB_USE: Use/grab
.verb