## Entering dark places
ON: *.location.dark
IF:
DO: 

PLAYER: I can't see anything at all in there. Better find some kind of light before going in.

## Entering dark places with a light source
ON: *.location.dark
IF: *.item.illumination>5.location=PLAYER
DO: PLAYER.location=CAVE.fear+2

## Picking up items
ON: *.item
IF: 
DO: $.location=PLAYER

PLAYER.pickup_anim
PLAYER: That might be useful. I'll take it with me.

## Items that cannot picked up
ON: *.item.!can_pickup
IF: 
DO:

PLAYER: I cannot pick that up.

# Observe unlit torch
ON: TORCH.location=PLAYER.illumination=0

PLAYER: A perfectly useful torch, except for the fact that is unlit.

# Light the torch

ON: LIGHTER.location=PLAYER.fuel>0
IF: TORCH.location=PLAYER.illumination=0
DO: TORCH.illumination=7.LIGHTER.fuel-1.PLAYER.fear-1

PLAYER: I have a bright torch now, fear no more!

## Moving around
ON: *.location
IF:
DO: PLAYER.location=$