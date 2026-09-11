# Zak reference manual — sources

This is the public-facing Zak language reference (not the internal design docs under `design/`, which stay a running log of decisions and rationale for contributors — this is the "how do I use it" manual).

One markdown file per namespace (`Array.md`, `Debug.md`, ...), built into static HTML by [mkdocs](https://www.mkdocs.org/):

```
npm run guide
```

reads everything in this folder and writes the site to `../build/Guide` (gitignored, alongside every other Elm build output). Requires the project's Python virtualenv (`.venv`) to have `mkdocs` installed — `pip install -r requirements.txt` from the project root sets that up.

Only `literals`/`syntax`/control-flow pages are still missing — everything the interpreter currently exposes as a built-in function is covered.
