# Proposal: stereo pan for elm-audio

A proposal to add left/right panning to [`MartinSStewart/elm-audio`](https://package.elm-lang.org/packages/MartinSStewart/elm-audio/latest/), written against version 4.0.4. It's already implemented and tested on the [`stereo-pan` branch of our fork](https://github.com/passiomatic/elm-audio/tree/stereo-pan), one commit on top of `master`.

## Why

We use elm-audio for the sound of a point-and-click adventure game engine written in Elm. Many sounds come from something on screen: footsteps, a ringing phone, a radio. Classic adventure engines pan these sounds so they follow their source across the screen, for example `pan = clamp(-1, 1, (sourceX - cameraX) / (screenWidth / 2))`, updated every frame.

elm-audio already does everything else we need: looping, volume, volume timelines and playback rate. Pan is the one feature we can't get from it, and the Web Audio API supports it directly, through `StereoPannerNode`.

## The API: one new function

```elm
{-| Move audio towards the left or the right speaker.
-1 is fully left, 0 is centered (the default), and 1 is fully right.
Nested pans add up, and the sum is clamped between -1 and 1.

    import Audio


    -- A footstep that follows a character across the screen
    footstep characterX screenWidth source startTime =
        Audio.audio source startTime
            |> Audio.pan ((characterX - screenWidth / 2) / (screenWidth / 2))

-}
pan : Float -> Audio -> Audio
```

### Why an effect, not a field in `PlayAudioConfig`

- **It isn't a breaking change.** `PlayAudioConfig` is an exposed record alias, so a new field would break every app that writes the config as a full record literal, and need a major version. `EffectType` isn't exposed, so a new function and a new effect case can ship as a minor version. `elm diff` against 4.0.4 confirms it: MINOR.
- **It fits what's already there.** Pan, like volume, is something applied on top of a sound, and it can be applied to a whole `group`. Nested `scaleVolume` effects multiply and nested `offsetBy` effects add; nested pans add too.
- **It changes every frame for a moving source.** The diff already updates a changed value without restarting the sound (`setVolume`, `setPlaybackRate`), and pan works the same way: a new `setPan` action.

### Clamping happens once, at the end

Nested pans add up as raw numbers, and the sum is clamped only when it's sent to JS. Clamping at every level would make the result depend on the nesting order: 1, then 1, then -1 would give 0 instead of 1.

## What the branch changes

### `Audio.elm`

A new effect, and a `pan` field on `FlattenedAudio` that starts at 0 for a basic sound:

```elm
type EffectType
    = ScaleVolume { scaleBy : Float }
    | ScaleVolumeAt { volumeAt : Nonempty ( Time.Posix, Float ) }
    | Offset Duration
    | Pan { panBy : Float }


pan : Float -> Audio -> Audio
pan panBy audio_ =
    Effect
        { effectType = Pan { panBy = panBy }
        , audio = audio_
        }
```

`flattenAudio` adds each pan to the sum:

```elm
                Pan { panBy } ->
                    List.map
                        (\a -> { a | pan = panBy + a.pan })
                        (flattenAudio effect.audio)
```

`encodeStartSound` sends the clamped sum, and `updateAudioState` diffs it next to the other values, with a new `encodeSetPan`:

```elm
clampedPan : FlattenedAudio -> Float
clampedPan audio_ =
    clamp -1 1 audio_.pan

-- encodeStartSound
        , ( "pan", JE.float (clampedPan audio_) )

-- updateAudioState
                            , encodeValue clampedPan encodeSetPan
```

Because the diff compares clamped values, a change from 2 to 1.5 sends nothing: both play fully right.

Plus `pan` in the module's `exposing` list and its `@docs` line, next to `scaleVolume`, `scaleVolumeAt` and `offsetBy`.

### `audio.js`

`playSound` takes the pan as a new last argument (the `startSound` action passes `audio.pan`) and puts a `StereoPannerNode` right after the gain node:

```js
// An older elm-audio sends no pan: play it centered.
let pannerNode = context.createStereoPanner();
pannerNode.pan.setValueAtTime(pan ?? 0, 0);

connectNodes([
    source,
    gainNode,
    pannerNode,
    ...timelineGainNodes,
    context.destination,
]);
```

A new action sets it while the sound plays:

```js
case "setPan": {
    let value = audioPlaying[audio.nodeGroupId];
    value.nodes.pannerNode.pan.setValueAtTime(audio.pan, 0);
    break;
}
```

Two existing actions change:

- **`stopSound`** also disconnects the panner.
- **`setVolumeAt`** used to disconnect `gainNode` and rebuild the chain from it. With the panner after the gain node, it now disconnects and rebuilds from `pannerNode`, or the rebuilt chain would bypass the panner.

The JSDoc types gain `pannerNode` too.

### The rest

- **`tests/Tests.elm`:** six new tests. A sound starts centered; a panned sound starts with its pan; nested pans add up; the sum is clamped whatever the nesting order; changing the pan of a playing sound sends `setPan`; a change that clamps to the same value sends nothing. All seven tests pass (with `Audio` exposing everything, as the test file's note says).
- **`README.md` and `example/index.html`:** the minified JS is regenerated from the new `audio.js`, with terser (`--compress --mangle`). We couldn't find which tool made the old minified code, so the text differs in more places than the change itself.
- **`changelog.md`:** a 4.1.0 entry that tells users to copy the new `audio.js`. `elm.json`'s version is left for you to bump.

## How it was tested

Besides the unit tests, we built a small app against the branch's `src/` and ran it in headless Chromium, with the output tapped into a left and a right analyser. We did that twice, with `src/audio.js` and with the minified code from the README, and got the same results:

- Pan -1 puts all of the sound on the left and nothing on the right; pan 1 does the opposite; 0 is balanced.
- After a `scaleVolumeAt` fade, which rebuilds the node chain, the sound stays panned at about half the volume, and later pan changes still work.
- An inner pan of 1 inside a `group` panned -1 comes out centered.
- A `startSound` message with no `pan`, as an older elm-audio sends it, plays centered.
- Each sound creates one panner node, and there are no console errors.

`elm-review` reports one issue, `JsonParseError`'s unused argument, which `master` has too.

## Things to consider

- **Browser support:** `StereoPannerNode` is supported since Safari 14.1, Firefox 37 and Chrome 41 (MDN browser compatibility data). It accepts both mono and stereo sources.
- **Compatibility between the Elm and the JS halves:** the new `audio.js` still works with an older elm-audio, which sends no `pan`. The other way round doesn't work: the new Elm code with an old `audio.js` sends `setPan` actions the old JS ignores, so sounds play centered. That's the usual "copy the new `audio.js`" step.
- **Clicks when the pan moves:** `setValueAtTime` jumps straight to the new value, like the existing volume updates do. A sound whose source moves every frame might click; `setTargetAtTime(pan, context.currentTime, 0.02)` would smooth the change. Either choice works for us.
- **A pan timeline:** a `panAt`, like `scaleVolumeAt`, could come later. We don't need it: updating `pan` every frame covers our use.

If the shape works for you, we'll open a pull request from the branch, and we're happy to change anything you'd like done differently.
