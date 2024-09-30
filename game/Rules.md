## Entering dark places
ON: *.location.dark
IF:
DO: 

You can't see anything at all in there. Better find some kind of light before going in.

## Entering dark places with a light source
ON: *.location.dark
IF: *.item.illumination>5.location=PLAYER
DO: PLAYER.location=CAVE.fear+2

You can see well enough to enter this dark space.

## Picking up items
ON: *.item
IF: 
DO: $.location=PLAYER

That might be useful. You take it with you.

## Items that cannot picked up
ON: *.item.!can_pickup
IF: 
DO:

I cannot pick that up.

# Observe unlit torch
ON: TORCH.location=PLAYER.illumination=0

A perfectly useful torch, except for the fact that is unlit.

# Light the torch

ON: LIGHTER.location=PLAYER.fuel>0
IF: TORCH.location=PLAYER.illumination=0
DO: TORCH.illumination=7.LIGHTER.fuel-1.PLAYER.fear-1

Brilliant! You have a bright torch now, fear no more!

## Moving around
ON: *.location
IF:
DO: PLAYER.location=$

You go explore over there.