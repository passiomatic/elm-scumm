# Tools to-do's 

Low priority tasks for the engine-related tools.

# SceneStudio

~~1) Add auto-center object option: scroll scene to center the selected object whithin the viewport~~
2) Use space bar to scroll: press the space bar then drag the mouse pointer.
3) Add parallax scrolling mode: like 2) but it's on the layers have different scrolling speed based on their "parallax" value. 
4) ~~Add support for ambient light (show, set color, lights on/off)~~ Done: the Ambient Light toggle and color field, and the Lights toggle (outlines and a list, see `design/Lighting.md`). Lights can't be edited or switched one by one yet.
* Press `del` to remove current selected actor 

# AnimationStudio

1) Move down and center below current frame the "transport" play/stop button and loop mode toggler, like in media player apps. 
2) Add "left arrow" and "right arrow" keyboard shortcuts to navigate to the prev and next frame. This should work when looping is on too by cycling back to the first and last frame.