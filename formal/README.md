# Formal specification of the critical-friction controller (Lean 4)

This folder specifies the *controller* of the critical-friction skill in Lean 4 and proves invariants about it. The controller covers the routing table, the session user model, how friction is chosen and adjusted, and the override rules. The POLANYI++ heuristics and methods (b/m identifiers) stay informal. Lean does not check that b4 finds a presupposition or that a prompt really is pedagogical. Those judgements enter the spec as inputs, and the spec constrains what the controller does with them.

The spec is documentation and a test oracle. The prompt (`SKILL.md`, `portable/critical-friction-prompt.md`) is **not** compiled from it, so the model keeps its flexibility. Transcripts can be checked against the spec after the fact.

What this licenses in a paper: a *verified specification* of the mediation policy, meaning the stated rules are consistent and have the properties listed below. It says nothing about efficacy.

## Files

| File | Content |
|---|---|
| `CriticalFriction/Routing.lean` | Layer 1: tags, the routing table (design parameters), ambiguity resolution, `/profile` partial forms |
| `CriticalFriction/Controller.lean` | Layers 3–4: typed prompts, user model, Layer-4 rules, state machine, `Conforms` (what a turn must satisfy), `Params` (design thresholds) |
| `CriticalFriction/Invariants.lean` | Theorems about every reachable state and every conforming turn |
| `CriticalFriction/Trace.lean` | Transcript checker: replays a trace through the spec |
| `CriticalFriction/TraceTests.lean` | `#guard` tests of the checker (run on every build) |
| `Main.lean` | `cfcheck`, the command-line checker |
| `../scripts/extract_trace.py` | Turns a transcript (annotated Markdown, demo Markdown or JSON export) into a trace |

## Build and check

Install Lean with [elan](https://github.com/leanprover/elan); `lean-toolchain` pins Lean 4.33.0. There are no dependencies (no Mathlib).

```sh
cd formal
lake build                      # type-checks the spec, all proofs and the checker tests
python3 ../scripts/extract_trace.py ../demo_transcript.md -o /tmp/demo.trace
lake exe cfcheck /tmp/demo.trace
```

A failed proof or `#guard` fails `lake build`. `cfcheck` exits with 1 if it finds a violation. No proof uses `sorry` or `native_decide`; `#print axioms` shows only `propext` and `Quot.sound`.

## Design parameters

All thresholds are marked `DESIGN PARAMETER` in the source. SKILL.md says they are "set by design judgment, not empirical calibration (Gangemi & Lucifora 2026, Section 5.2)".

| Parameter | Value | Where |
|---|---|---|
| Minimum prompts per row, profile, skip policy | the SKILL.md table | `Routing.lean`, `table` |
| `reduceDepth`: rule 1 needs depth ≥ | 2 | `Params` |
| `holdDepth`: rule 2 needs depth ≤ | 1 | `Params` |
| `overNum / overDen`: rule 3 needs overrides > | 3/5 = 0.6, strict, exact arithmetic | `Params` |
| `maxPerTurn`: prompts in one turn at most | 3 | `Params` |

The controller invariants are proved **for every value of `Params`**, so they do not depend on these numbers. The routing theorems are about this particular table. If the table changes, `lake build` re-checks them.

## What is proved

Routing (`Routing.lean`):
- `route_unique`: every one of the 8 tags matches exactly one row, so the table is total and no rows overlap.
- `core_commitment`: `(creation, learning, *)` and `(*, learning, high)` route to at least 1 prompt.
- `skip_always_iff`: only `(*, performance, low)` may skip Layer 3 unconditionally.
- `requiredKinds_fit`: the kinds named in a cell never outnumber its minimum.
- `profile_monotone`: a higher profile never has fewer minimum prompts.
- `resolve_higher_friction`: for each of the 27 partial tags, the resolved tag is a completion with the most minimum prompts ("route to the higher-friction neighbour"). Ties are broken by the stricter skip column, then by required kinds (`Row.score`).
- `applyProfile_keeps`: `/profile` partial forms keep the missing dimensions.

Controller (`Invariants.lean`), for every reachable state and every conforming turn:
- `friction_never_below_min` (invariant 1): the friction target never drops below the task-type minimum, through any sequence of answers, commands, re-routings and Layer-4 adjustments. Proved by induction over reachable states (`target_ge_min`).
- `overconfident_never_lowers` (invariant 2): with depth ≤ 1 and overconfidence, friction is never lowered.
- `high_overrides_explain_and_offer` (invariant 3): above the override threshold the turn explains the friction and offers `/off`, unless friction is already off.
- `skipped_le_issued`: the override frequency stays in [0, 1]. `no_override_alarm_without_prompts`: rule 3 cannot fire before any prompt has been issued.
- `count_ignores_subquestions`, `skip_counts_each`, `suppressed_counted`: one tagged prompt counts as one; `/skip` skips each pending prompt; prompts suppressed by `/off` count as issued and overridden.
- `rules_disjoint`, `adjust_rule1`, `adjust_rule2`, `adjust_other`: the Layer-4 rules never conflict, and the controller follows them.
- `overrides_keep_tag`: no command except `/profile` changes the routing tag.
- `no_skip_rows_deliver_min`, `consent_rows`: in rows marked "no", nothing is generated before the minimum number of prompts has been delivered, whatever the user overrides. In rows "with explicit consent", generating below the minimum needs `/off`, the user's confirmation, and one delivered prompt.
- `core_commitment_runtime`: for `(creation, learning, *)` and `(*, learning, high)`, no conforming turn generates before at least one typed prompt has been delivered, with no exception.
- `per_turn_cap`: no turn asks more than `maxPerTurn` prompts.

Invariants 2 and 3 follow almost directly from the definition of `Conforms`. Their value is that they state the requirement in one place, where the checker and later edits of the spec are held to it. Invariant 1 and the counting invariant are the ones that need real induction.

## The transcript checker

`extract_trace.py` only observes: header values, type tags, commands, and three markers (generation, explanation, `/off` offer). The markers are guessed from the wording unless the turn carries `<!-- cf: gen explain offer -->`. All checking is done in Lean by replaying the trace through `userStep` and `assistantStep`. The checker reports:

- **violations**: override counts that differ from the spec; a user model updated without evidence, or before any prompt; generation before the target number of prompts, or without the kinds a row requires; prompts delivered while friction is off; above-threshold turns without an explanation and `/off` offer; malformed or missing type tags; missing header lines outside `/quiet`; a header that announces fewer prompts than the row minimum.
  Also more than `maxPerTurn` prompts in one turn.
- **warnings**: fewer prompts than the previous turn under rule 2 (a proxy, because the target is not visible in transcripts), and re-routing without `/profile`.

Results on the current files:

| Transcript | Result |
|---|---|
| `demo_transcript.md` (current) | conforms: 0 violations, 0 warnings |
| `demo_transcript.md` before PR 2 | 5 violations: the four mis-counted override headers (`0/1`, `0/2`, `0/3`, `1/4`, where the spec expects `0/3`, `0/4`, `0/5`, `1/6`) and the missing header on the `/why` answer. The first four are the counting bug that PR 2 fixed. |

Limits: the checker cannot see prompts hidden by `/quiet` or untagged questions, and cannot judge whether depth and calibration values are right. It checks only when they change and whether they are consistent.

## Inconsistencies found in SKILL.md, and how they were fixed

The first version of the spec found these. Each was fixed in `SKILL.md`, the portable prompt, the demo and the spec together. Where a fix needed a choice, it followed the reading closest to the article and to the core commitment that friction is never silently removed. Any choice can be reverted by editing the text and the named spot in the spec.

| | Fault | Fix chosen | Spec |
|---|---|---|---|
| F1 | Retrieval was used as a kind but missing from the list of Layer-3 types | Retrieval added: five types | `Kind` |
| F2 | "Min. friction prompts" could be read per turn or per task. The portable prompt capped each turn at the minimum | Per task: typed prompts delivered before generation, over several turns. Skipped prompts count. At most 3 per turn | `gen_guard`, `maxPerTurn` |
| F3 | `/off` against "Skip Layer 3: no", and "explicit consent" undefined | "no": `/off` is logged and its cost stated, the minimum is still delivered, then friction stops. "with consent": the user confirms after the warning (`/off yes`) | `suppressionPermitted` |
| F4 | `/quiet` hid the type tags, which are "non-negotiable", and was "logged as an override" with unclear effect on the ratio | `/quiet` hides only the header lines. Tags stay. It is logged but not counted in the ratio | `userStep` |
| F5 | No Layer-4 rule for states outside rules 1 and 2 | Keep friction where it is | `Adjust.keep` |
| F6 | Header on every turn, but the demo's `/why` answer had none | Header on every turn, including `/why` and `/status` answers. Transcript fixed | checker |
| F7 | `/profile` was listed with the overrides but changes the tag | `/profile` re-routes, resets friction to the new minimum, keeps delivered prompts, is reported, and is not an override. Overrides are `/skip`, `/off`, `/quiet` | `userStep` |
| F8 | `(creation, learning, low)` with consent could produce output with no prompt, against the core commitment | Consent skipping needs one delivered typed prompt first, so the core commitment has no exception | `core_commitment_runtime` |
| F9 | Rule 3 repetition, and ties among "higher-friction neighbours" | One line on every turn above 0.6, plus the `/off` offer unless friction is off. Ties go to the stricter skip column, then to required kinds | `Conforms.overrides`, `Row.score` |
| F10 | "Start of the turn" was ambiguous for the header counts | After the user's message, before this turn's prompts | `headerOf` |
