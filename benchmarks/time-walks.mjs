// Times single calls of the pathfinding functions on the real walks and
// scenes in benchmarks/src/Walks.elm: findPath per walk, and regions, the
// once-per-scene graph build.
//
// Run from the repo root:
//   node benchmarks/time-walks.mjs [runs per walk, default 10]
//
// Each call is a fresh start of the TimeWalks worker, whose init runs the
// task. That adds the worker's own start-up, well under a millisecond.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";

const BENCHMARKS = import.meta.dirname;
const OUTPUT = path.join(BENCHMARKS, "elm-stuff", "time-walks.js");
const RUNS = Number(process.argv[2] ?? 10);
const WARMUP = 2;

// benchmarks/elm.json is the app's own, with this folder's src added, so
// it's rewritten from it on every run and never falls behind. It's
// compiled with the project's own compiler.
const appElmJson = JSON.parse(fs.readFileSync(path.join(BENCHMARKS, "..", "elm.json"), "utf8"));
const elmJson = { ...appElmJson, "source-directories": ["src", ...appElmJson["source-directories"].map((dir) => path.join("..", dir))] };
fs.writeFileSync(path.join(BENCHMARKS, "elm.json"), JSON.stringify(elmJson, null, 4) + "\n");
const elm = createRequire(import.meta.url).resolve("elm/bin/elm");
execFileSync(elm, ["make", "src/TimeWalks.elm", "--optimize", `--output=${OUTPUT}`], { cwd: BENCHMARKS, stdio: "ignore" });
const { Elm } = createRequire(import.meta.url)(OUTPUT);

// Outgoing port messages from init arrive just after init returns.
const start = (index) =>
  new Promise((resolve) => {
    const app = Elm.TimeWalks.init({ flags: index });
    app.ports.result.subscribe(resolve);
    app.ports.names.subscribe(resolve);
  });

const names = await start(Number.MAX_SAFE_INTEGER);
console.log(`${RUNS} calls each after ${WARMUP} warm-up calls (ms)\n`);
console.log(" median      min      max  result  call");
for (const [index, name] of names.entries()) {
  let value;
  const times = [];
  for (let run = 0; run < WARMUP + RUNS; run++) {
    const before = performance.now();
    value = await start(index);
    const elapsed = performance.now() - before;
    if (run >= WARMUP) times.push(elapsed);
  }
  times.sort((a, b) => a - b);
  const ms = (t) => t.toFixed(1).padStart(7);
  console.log(`${ms(times[Math.floor(times.length / 2)])}  ${ms(times[0])}  ${ms(times.at(-1))}  ${String(value).padStart(6)}  ${name}`);
}
