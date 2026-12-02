------------------------------ MODULE ImageDeletion ------------------------------
(* Static build (`output: 'static'`): which original image files under dist/_astro/   *)
(* the build deletes, and whether a page still links to one of them.                 *)
(*                                                                                    *)
(* Code this model describes (paths from the repo root):                             *)
(*  - packages/astro/src/assets/vite-plugin-assets.ts                                *)
(*      load handler: emits each imported source image, records it per environment, *)
(*      adds client imports to referencedImages.                                     *)
(*      generateBundle: groups source paths by output fileName and merges the       *)
(*      groups into sharedImageFiles.                                                *)
(*  - packages/astro/src/core/build/vite-build-config.ts                             *)
(*      assetFileNames: `${build.assets}/[name].[hash][extname]`.                    *)
(*  - packages/astro/src/core/build/static-build.ts                                  *)
(*      build order prerender then client; ssrMoveAssets renames prerender assets   *)
(*      into the client folder before generatePages.                                 *)
(*  - packages/astro/src/core/build/generate.ts                                      *)
(*      images.addSharedReferences(internals.sharedImageFiles) before generation.   *)
(*  - packages/astro/src/assets/build/generate.ts                                    *)
(*      StaticImageRegistry (addStaticImages, addSharedReferences) and              *)
(*      generateImagesForPath, which unlinks the original when its originalSrcPath  *)
(*      is not in referencedImages.                                                  *)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS
    Images,    \* source image paths (imageMetadata.fsPath)
    Contents,  \* distinct file contents; equal content gives an equal [hash]
    Names      \* file basenames, the [name] part of the output file name

Envs == {"prerender", "client"}

VARIABLES
    content,    \* content[p]: the bytes of source image p
    name,       \* name[p]: the basename of source image p
    loads,      \* loads[e]: source images the load handler emitted in environment e
    reps,       \* reps[e]: per content in e, the image whose name Rolldown gives the deduplicated file
    rawUse,     \* prerender images whose .src a page renders (api.markReferenced)
    optimized,  \* prerender images passed to <Image>/getImage (staticImages entries)
    pending,    \* pending[e]: fileName groups e's generateBundle has not merged yet
    shared,     \* sharedImageFiles; {} stands for "no entry"
    referenced, \* referencedImages
    todo,       \* staticImages entries (output files) generateImagesForPath has not run for
    deleted,    \* output files generateImagesForPath unlinked
    phase       \* "bundle" | "generate" | "done"

vars == <<content, name, loads, reps, rawUse, optimized, pending, shared,
          referenced, todo, deleted, phase>>

\* The output file Rolldown writes for source image p in environment e. Rolldown writes
\* identical content once per bundle, under the name of the first image it emitted.
FileName(e, p) ==
    LET r == CHOOSE q \in reps[e] : content[q] = content[p]
    IN <<name[r], content[p]>>

\* Environments whose images fsPathsByFileName holds when e's generateBundle runs.
\* static-build.ts builds the prerender environment before the client environment.
BuiltBy(e) == IF e = "prerender" THEN {"prerender"} ELSE Envs

\* fsPathsByFileName as e's generateBundle iterates it: one map shared by every environment.
Groups(e) ==
    LET emitted == UNION {{<<d, p>> : p \in loads[d]} : d \in BuiltBy(e)}
    IN { {x[2] : x \in {y \in emitted : FileName(y[1], y[2]) = f}} :
            f \in {FileName(y[1], y[2]) : y \in emitted} }

\* Output files that some page links to.
Linked ==
    {FileName("client", p) : p \in loads["client"]}
        \cup {FileName("prerender", p) : p \in rawUse}

\* Every staticImages entry is keyed by its original's output path (originalPath).
EntryFiles == {FileName("prerender", p) : p \in optimized}

\* addStaticImages keeps the originalSrcPath of the first image registered for a path.
EntrySources(f) == {p \in optimized : FileName("prerender", p) = f}

ValidReps(e, r) ==
    /\ r \subseteq loads[e]
    /\ \A c \in {content[p] : p \in loads[e]} :
          Cardinality({q \in r : content[q] = c}) = 1

Init ==
    /\ content \in [Images -> Contents]
    /\ name \in [Images -> Names]
    /\ loads \in [Envs -> SUBSET Images]
    /\ reps \in {r \in [Envs -> SUBSET Images] : \A e \in Envs : ValidReps(e, r[e])}
    /\ rawUse \in SUBSET loads["prerender"]
    /\ optimized \in SUBSET loads["prerender"]
    /\ pending = [e \in Envs |-> Groups(e)]
    /\ shared = [p \in Images |-> {}]
    \* The load handler adds every client import; markReferenced adds raw .src use.
    /\ referenced = loads["client"] \cup rawUse
    /\ todo = {}
    /\ deleted = {}
    /\ phase = "bundle"

\* One iteration of the merge loop in generateBundle. static-build.ts builds the
\* prerender environment before the client environment.
MergeGroup(e, g) ==
    /\ phase = "bundle"
    /\ g \in pending[e]
    /\ e = "client" => pending["prerender"] = {}
    /\ pending' = [pending EXCEPT ![e] = @ \ {g}]
    /\ IF Cardinality(g) < 2
          THEN UNCHANGED shared
          ELSE LET merged == g \cup UNION {shared[p] : p \in g}
               IN shared' = [p \in Images |-> IF p \in merged THEN merged ELSE shared[p]]
    /\ UNCHANGED <<content, name, loads, reps, rawUse, optimized, referenced, todo, deleted, phase>>

\* StaticImageRegistry.addSharedReferences: one pass over a copy of referencedImages.
AddSharedReferences ==
    /\ phase = "bundle"
    /\ \A e \in Envs : pending[e] = {}
    /\ referenced' = referenced \cup UNION {shared[p] : p \in referenced}
    /\ todo' = EntryFiles
    /\ phase' = "generate"
    /\ UNCHANGED <<content, name, loads, reps, rawUse, optimized, pending, shared, deleted>>

\* generateImagesForPath for one staticImages entry. ssrMoveAssets already moved the
\* prerender files into the client folder, so the unlink hits the file every page uses.
GenerateEntry(f) ==
    /\ phase = "generate"
    /\ f \in todo
    /\ \E src \in EntrySources(f) :
          deleted' = IF src \in referenced THEN deleted ELSE deleted \cup {f}
    /\ todo' = todo \ {f}
    /\ UNCHANGED <<content, name, loads, reps, rawUse, optimized, pending, shared, referenced, phase>>

Finish ==
    /\ phase = "generate"
    /\ todo = {}
    /\ phase' = "done"
    /\ UNCHANGED <<content, name, loads, reps, rawUse, optimized, pending, shared,
                   referenced, todo, deleted>>

Done == phase = "done" /\ UNCHANGED vars

Next ==
    \/ \E e \in Envs : \E g \in pending[e] : MergeGroup(e, g)
    \/ AddSharedReferences
    \/ \E f \in todo : GenerateEntry(f)
    \/ Finish
    \/ Done

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* Properties *)

\* The promise: the build never deletes an output file that a page links to.
NoBrokenLink == phase = "done" => Linked \cap deleted = {}

Symmetry == Permutations(Images) \cup Permutations(Names) \cup Permutations(Contents)
=============================================================================
