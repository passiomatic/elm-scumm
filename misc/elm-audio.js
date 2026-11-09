/*
 * elm-audio's JavaScript side (MartinSStewart/elm-audio, src/audio.js),
 * copied from the `stereo-pan` branch of our fork, passiomatic/elm-audio,
 * at commit 5300fbb3752221e85da71f0a7308dcc1a34a03c0. That's upstream
 * master 39c7df97484ac0277dbc4f201ef3488c5cce1973 (March 2024) plus
 * stereo pan: the `pan` and `setPan` that the same branch's Elm side,
 * elm.json's `../elm-audio/src`, sends (design/Sounds.md). game.html loads
 * it and calls startAudio(app).
 *
 * Two local changes, each marked "elm-adventure:" below
 * (design/Sounds.md, phase 2):
 *   - resume the AudioContext on the first click or key press: browsers
 *     create it suspended until the page is interacted with, and the
 *     original never calls resume();
 *   - don't copy a looping sound's buffer when its loop already fits in
 *     it: the original always copies it plus 10 s of silence, in case the
 *     loop end moves later, doubling a loop's memory while it plays (our
 *     loop points never leave the file). "Fits" allows one sample over:
 *     decoded at another sample rate (Chromium decodes to 48 kHz), a
 *     file can come out a fraction of a sample shorter than its loop end,
 *     which Web Audio clamps to the buffer's end anyway.
 *
 * Copyright 2020 Martin Stewart
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the
 * "Software"), to deal in the Software without restriction, including
 * without limitation the rights to use, copy, modify, merge, publish,
 * distribute, sublicense, and/or sell copies of the Software, and to
 * permit persons to whom the Software is furnished to do so, subject to
 * the following conditions:
 *
 * The above copyright notice and this permission notice shall be included
 * in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
 * OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 * MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
 * CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
 * TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
 * SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

/**
 * @param {{ ports: { audioPortFromJS: { send: (arg: { type: number; samplesPerSecond?: number; requestId?: number; error?: any; bufferId?: number; durationInSeconds?: number; }) => void; }; audioPortToJS: { subscribe: (arg: (message: any) => void) => void; }; }; }} app
 */
function startAudio(app) {
    window.AudioContext =
        window.AudioContext || window.webkitAudioContext || false;
    if (window.AudioContext) {
        /** @type {AudioBuffer[]} */
        let audioBuffers = [];
        let context = new AudioContext();
        /** @type {{ [key: number]: { bufferId: any; nodes: {sourceNode: AudioBufferSourceNode; gainNode: GainNode; pannerNode: StereoPannerNode; volumeAtGainNodes: GainNode[] } } }} */
        let audioPlaying = {};

        // elm-adventure: browsers start the context suspended until the
        // page is clicked or typed into; resume it on the first one.
        function resumeContext() {
            if (context.state === "suspended") {
                context.resume();
            }
            window.removeEventListener("pointerdown", resumeContext);
            window.removeEventListener("keydown", resumeContext);
        }
        window.addEventListener("pointerdown", resumeContext);
        window.addEventListener("keydown", resumeContext);

        app.ports.audioPortFromJS.send({
            type: 2,
            samplesPerSecond: context.sampleRate,
        });

        /**
         * @param {{ audioUrl: string; requestId: number }} audio
         */
        async function loadAudio(audio) {
            let responseBuffer;
            try {
                const response = await fetch(audio.audioUrl);
                responseBuffer = await response.arrayBuffer();
            } catch {
                app.ports.audioPortFromJS.send({
                    type: 0,
                    requestId: audio.requestId,
                    error: "NetworkError",
                });
                return;
            }

            try {
                const buffer = await context.decodeAudioData(responseBuffer);

                let bufferId = audioBuffers.length;
                audioBuffers.push(buffer);

                app.ports.audioPortFromJS.send({
                    type: 1,
                    requestId: audio.requestId,
                    bufferId: bufferId,
                    durationInSeconds: buffer.length / buffer.sampleRate,
                });
            } catch (error) {
                app.ports.audioPortFromJS.send({
                    type: 0,
                    requestId: audio.requestId,
                    error: error.message,
                });
            }
        }

        /**
         * @param {number} posix
         * @param {number} currentTimePosix
         */
        function posixToContextTime(posix, currentTimePosix) {
            return (posix - currentTimePosix) / 1000 + context.currentTime;
        }

        /**
         * @param {AudioBufferSourceNode} sourceNode
         * @param {{ loopStart: number; loopEnd: number; } | null} loop
         */
        function setLoop(sourceNode, loop) {
            if (loop) {
                sourceNode.loopStart = loop.loopStart / 1000;
                sourceNode.loopEnd = loop.loopEnd / 1000;
                sourceNode.loop = true;
            } else {
                sourceNode.loop = false;
            }
        }

        /**
         * @param {number} startAt
         * @param {number} startValue
         * @param {number} endAt
         * @param {number} endValue
         * @param {number} time
         */
        function interpolate(startAt, startValue, endAt, endValue, time) {
            let t = (time - startAt) / (endAt - startAt);
            if (Number.isFinite(t)) {
                return t * (endValue - startValue) + startValue;
            } else {
                return startValue;
            }
        }

        /**
         * @param {{ volume: number; time: number; }[][]} volumeAt
         * @param {number} currentTime
         */
        function createVolumeTimelineGainNodes(volumeAt, currentTime) {
            return volumeAt.map((volumeTimeline) => {
                let gainNode = context.createGain();

                gainNode.gain.setValueAtTime(volumeTimeline[0].volume, 0);
                gainNode.gain.linearRampToValueAtTime(
                    volumeTimeline[0].volume,
                    0
                );
                let currentTime_ = posixToContextTime(currentTime, currentTime);

                for (let j = 1; j < volumeTimeline.length; j++) {
                    let previous = volumeTimeline[j - 1];
                    let previousTime = posixToContextTime(
                        previous.time,
                        currentTime
                    );
                    let next = volumeTimeline[j];
                    let nextTime = posixToContextTime(next.time, currentTime);

                    if (
                        nextTime > currentTime_ &&
                        currentTime_ >= previousTime
                    ) {
                        let currentVolume = interpolate(
                            previousTime,
                            previous.volume,
                            nextTime,
                            next.volume,
                            currentTime_
                        );
                        gainNode.gain.setValueAtTime(currentVolume, 0);
                        gainNode.gain.linearRampToValueAtTime(
                            next.volume,
                            nextTime
                        );
                    } else if (nextTime > currentTime_) {
                        gainNode.gain.linearRampToValueAtTime(
                            next.volume,
                            nextTime
                        );
                    } else {
                        gainNode.gain.setValueAtTime(next.volume, 0);
                    }
                }

                return gainNode;
            });
        }

        /**
         * @param {AudioNode[]} nodes
         */
        function connectNodes(nodes) {
            for (let j = 1; j < nodes.length; j++) {
                nodes[j - 1].connect(nodes[j]);
            }
        }

        /**
         * @param {AudioBuffer} buffer
         * @param {number} volume
         * @param {{ volume: number; time: number; }[][]} volumeTimelines
         * @param {number} startTime
         * @param {number} startAt
         * @param {number} currentTime
         * @param {{ loopEnd: number; loopStart: number; } | null} loop
         * @param {number} playbackRate
         * @param {number | undefined} pan
         * @returns {{ sourceNode: AudioBufferSourceNode; gainNode: GainNode; pannerNode: StereoPannerNode; volumeAtGainNodes: GainNode[] }}
         */
        function playSound(
            buffer,
            volume,
            volumeTimelines,
            startTime,
            startAt,
            currentTime,
            loop,
            playbackRate,
            pan
        ) {
            let source = context.createBufferSource();

            if (loop) {
                // Add an extra 10 seconds so there's some room if the loopEnd gets moved back later
                let durationInSeconds =
                    10 +
                    loop.loopEnd / 1000 -
                    buffer.length / buffer.sampleRate;
                // elm-adventure: only when the loop doesn't fit the buffer,
                // give or take a sample.
                let loopFits =
                    loop.loopEnd / 1000 <=
                    (buffer.length + 1) / buffer.sampleRate;
                if (durationInSeconds > 0 && !loopFits) {
                    let sampleCount =
                        buffer.getChannelData(0).length +
                        Math.ceil(durationInSeconds * buffer.sampleRate);
                    let newBuffer = context.createBuffer(
                        buffer.numberOfChannels,
                        sampleCount,
                        context.sampleRate
                    );

                    for (let i = 0; i < buffer.numberOfChannels; i++) {
                        newBuffer.copyToChannel(buffer.getChannelData(i), i);
                    }
                    source.buffer = newBuffer;
                } else {
                    source.buffer = buffer;
                }
            } else {
                source.buffer = buffer;
            }

            source.playbackRate.value = playbackRate;
            setLoop(source, loop);

            let timelineGainNodes = createVolumeTimelineGainNodes(
                volumeTimelines,
                currentTime
            );

            let gainNode = context.createGain();
            gainNode.gain.setValueAtTime(volume, 0);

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

            if (startTime >= currentTime) {
                source.start(
                    posixToContextTime(startTime, currentTime),
                    startAt / 1000
                );
            } else {
                // TODO: offset should account for looping
                let offset = (currentTime - startTime) / 1000;
                source.start(0, offset + startAt / 1000);
            }

            return {
                sourceNode: source,
                gainNode: gainNode,
                pannerNode: pannerNode,
                volumeAtGainNodes: timelineGainNodes,
            };
        }

        app.ports.audioPortToJS.subscribe(async (message) => {
            let currentTime = new Date().getTime();
            for (let i = 0; i < message.audio.length; i++) {
                let audio = message.audio[i];
                switch (audio.action) {
                    case "stopSound": {
                        let value = audioPlaying[audio.nodeGroupId];
                        delete audioPlaying[audio.nodeGroupId];
                        value.nodes.sourceNode.stop();
                        value.nodes.sourceNode.disconnect();
                        value.nodes.gainNode.disconnect();
                        value.nodes.pannerNode.disconnect();
                        value.nodes.volumeAtGainNodes.map((node) =>
                            node.disconnect()
                        );
                        break;
                    }
                    case "setVolume": {
                        let value = audioPlaying[audio.nodeGroupId];
                        value.nodes.gainNode.gain.setValueAtTime(
                            audio.volume,
                            0
                        );
                        break;
                    }
                    case "setVolumeAt": {
                        let value = audioPlaying[audio.nodeGroupId];
                        value.nodes.volumeAtGainNodes.map((node) =>
                            node.disconnect()
                        );
                        value.nodes.pannerNode.disconnect();

                        let newGainNodes = createVolumeTimelineGainNodes(
                            audio.volumeAt,
                            currentTime
                        );

                        connectNodes([
                            value.nodes.pannerNode,
                            ...newGainNodes,
                            context.destination,
                        ]);

                        value.nodes.volumeAtGainNodes = newGainNodes;
                        break;
                    }
                    case "setLoopConfig": {
                        let value = audioPlaying[audio.nodeGroupId];

                        /* TODO: Resizing the buffer if the loopEnd value is past the end of the buffer.
                        This might not be possible to do so the alternative is to create a new audio
                        node (this will probably cause a popping sound and audio that is slightly out of sync).
                        */

                        setLoop(value.nodes.sourceNode, audio.loop);
                        break;
                    }
                    case "setPlaybackRate": {
                        let value = audioPlaying[audio.nodeGroupId];
                        value.nodes.sourceNode.playbackRate.setValueAtTime(
                            audio.playbackRate,
                            0
                        );
                        break;
                    }
                    case "setPan": {
                        let value = audioPlaying[audio.nodeGroupId];
                        value.nodes.pannerNode.pan.setValueAtTime(
                            audio.pan,
                            0
                        );
                        break;
                    }
                    case "startSound": {
                        let nodes = playSound(
                            audioBuffers[audio.bufferId],
                            audio.volume,
                            audio.volumeTimelines,
                            audio.startTime,
                            audio.startAt,
                            currentTime,
                            audio.loop,
                            audio.playbackRate,
                            audio.pan
                        );
                        audioPlaying[audio.nodeGroupId] = {
                            bufferId: audio.bufferId,
                            nodes: nodes,
                        };
                        break;
                    }
                }
            }

            const loads = message.audioCmds.map(loadAudio);
            await Promise.all(loads);
        });
    } else {
        console.log("Web audio is not supported in your browser.");
    }
}
