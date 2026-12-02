---
name: verify-image-deletion
description: Model-check that a static build never deletes an original image file a page still links to. Use when a change touches how astro:assets emits source images, tracks referencedImages or sharedImageFiles, names or moves built assets, or deletes originals in generateImagesForPath; or when asked to "verify image deletion" or debug a missing original image in dist/_astro.
---

# Verify image deletion

**Property.** In a static build, the build never deletes an output file under `dist/_astro/` that a built page links to.

**Harm when broken.** A deployed site shows a broken image, and nothing reports it at build time.

`astro build` deletes an image's original file when the image is only used for optimization (`<Image>`, `getImage`). Rolldown writes identical content once per bundle, and the static build moves prerender files into the client folder. Because of that, one output file can belong to several source images in several build environments. `ImageDeletion.tla` is a TLA+ model of that bookkeeping. The TLC model checker tries every combination of up to 3 source images, 2 basenames and 2 file contents, imported by the prerender and client environments in every way, and every order the merge loop can take.

## When to run it

Run it when a change touches any of the covered code below. Use `git diff <sync commit> -- <paths>` to see whether the covered code changed since the model was last confirmed.

| Code | What the model takes from it |
| --- | --- |
| `packages/astro/src/assets/vite-plugin-assets.ts`: the `load` handler of the `astro:assets:esm` plugin | Records each emitted image per environment (`emittedImagesByEnvironment`). Client imports and query-param imports go into `referencedImages`. |
| `packages/astro/src/assets/vite-plugin-assets.ts`: `generateBundle` next to that handler | Groups source paths by output `fileName` in `fsPathsByFileName`, one map that every environment shares (`Groups`). Merges the groups into `sharedImageFiles` (`MergeGroup`). |
| `packages/astro/src/core/build/vite-build-config.ts`: `assetFileNames` | Output name `[name].[hash][extname]` (`FileName`). |
| `packages/astro/src/core/build/static-build.ts`: build order, `ssrMoveAssets` | Prerender builds before client (`BuiltBy`). Prerender assets move into the client folder before `generatePages`. |
| `packages/astro/src/core/build/plugins/plugin-internals.ts`: `generateBundle` | Copies the live `referencedImages` and `sharedImageFiles` into `internals`. |
| `packages/astro/src/core/build/generate.ts`: `images.addSharedReferences(...)` | Shared references are added before image generation (`AddSharedReferences`). |
| `packages/astro/src/assets/build/generate.ts`: `StaticImageRegistry`, `generateImagesForPath` | The first `originalSrcPath` registered for an output path is kept. The original is unlinked when that path is not referenced (`GenerateEntry`). |

**Sync commit: the commit that added this skill.** Find it with `git log --diff-filter=A -1 --format=%H -- .agents/skills/verify-image-deletion/SKILL.md`. The model was last confirmed to describe the code above at that commit. When you confirm it against a later commit, replace this line with that commit's hash. Do that only after you have read the covered code at the new commit and confirmed the model still matches it, not merely because the check passed.

## Run

```sh
node .agents/skills/verify-image-deletion/run.mjs
```

The run takes about 10 seconds and needs Java 11 or later. On first use, it downloads tla2tools.jar v1.7.4 to `~/.cache/tlaplus/` and checks its SHA-256. It checks the invariant `NoBrokenLink` and exits 0 when it passes.

A `BAD` line prints TLC's output, including the counterexample trace. Read the trace with the pstack `/statechart` skill. It gives the shortest path to the violation in plain words. When the check passes, `/statechart` can also draw how the build moves between phases.

## Real bug or modeling error

A counterexample is a claim about the code. Before you act on it:

1. Map each step in the trace to the code in the table. If a step does something the code cannot do, the model is wrong. Fix the model, and leave the property alone.
2. If every step maps to the code, reproduce it with a real build. Add the trace's images and pages to `packages/astro/test/fixtures/core-image-deletion`, then add an assertion to the `build ssg` suite in `packages/astro/test/image-deletion.test.ts`. `src/pages/collision.astro` and its test are a worked example, using two `photo.jpg` files with the same bytes. Then run:

   ```sh
   pnpm -C packages/astro build
   pnpm -C packages/astro exec astro-scripts test "test/image-deletion.test.ts"
   ```

   The fixture uses the Markdoc and MDX integrations, which must be built first. A failing assertion is a bug: report it with the trace in code terms. Do not weaken the property or excuse the case to get a pass.

## Updating the model for an intended change

When the change touches covered code:

1. Change the matching definition in `ImageDeletion.tla` the same way, keeping one model step per indivisible step in the code.
2. Run the check.
3. Confirm it can still fail. Reapply each broken variant below to a scratch copy of the model and see `NoBrokenLink` violated. A check that cannot fail proves nothing. Each variant is a real bug, now fixed:
   - `AddSharedReferences` leaves `referenced` unchanged. This is the bug before #18825: identical images within one environment.
   - `MergeGroup` sets `shared[p]` to `g` instead of `merged`. This is the bug the second commit of #18825 fixed.
   - `BuiltBy(e) == {e}`, which groups per environment. An image only optimized in the prerender environment deleted a client import that had the same name and bytes.
   - `Init` sets `referenced = rawUse`, so client imports are no longer referenced.
4. Update the table and the sync commit.

## What this does not cover

- Server output (`output: 'server'`). The prerender folder is moved after generation, and `ssrMoveAssets` skips files that were already deleted. The `ssr` environment is also not modeled.
- Images reached only through query-param imports, content collections, Markdown, Markdoc or MDX. These are modeled only insofar as they emit through the same `load` handler.
- Remote images, cache behavior, and filesystem errors, which `generateImagesForPath` ignores.
- Rolldown's choice of name for deduplicated content is modeled as any one of the images that share it. That covers every load order, including orders that never happen in practice.
- Configurations beyond the bound: more than 3 images, 2 names or 2 contents.

A pass covers this model within this bound, not the whole build.
