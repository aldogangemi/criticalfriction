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

The controller invariants are proved **for every value of `Params`**, so they do not depend on these numbers. The routing theorems are about this particular table. If the table changes, `lake build` re-checks them.

## What is proved

Routing (`Routing.lean`):
- `route_unique`: every one of the 8 tags matches exactly one row, so the table is total and no rows overlap.
- `core_commitment`: `(creation, learning, *)` and `(*, learning, high)` route to at least 1 prompt.
- `skip_always_iff`: only `(*, performance, low)` may skip Layer 3 unconditionally.
- `requiredKinds_fit`: the kinds named in a cell never outnumber its minimum.
- `profile_monotone`: a higher profile never has fewer minimum prompts.
- `resolve_higher_friction`: for each of the 27 partial tags, the resolved tag is a completion with the most minimum prompts ("route to the higher-friction neighbour").
- `applyProfile_keeps`: `/profile` partial forms keep the missing dimensions.

Controller (`Invariants.lean`), for every reachable state and every conforming turn:
- `friction_never_below_min` (invariant 1): the friction target never drops below the task-type minimum, through any sequence of answers, commands, re-routings and Layer-4 adjustments. Proved by induction over reachable states (`target_ge_min`).
- `overconfident_never_lowers` (invariant 2): with depth ≤ 1 and overconfidence, friction is never lowered.
- `high_overrides_explain_and_offer` (invariant 3): above the override threshold the turn explains the friction and offers `/off`, unless friction is already off.
- `skipped_le_issued`: the override frequency stays in [0, 1]. `no_override_alarm_without_prompts`: rule 3 cannot fire before any prompt has been issued.
- `count_ignores_subquestions`, `skip_counts_each`, `suppressed_counted`: one tagged prompt counts as one; `/skip` skips each pending prompt; prompts suppressed by `/off` count as issued and overridden.
- `rules_disjoint`, `adjust_rule1`, `adjust_rule2`, `adjust_other`: the Layer-4 rules never conflict, and the controller follows them.
- `overrides_keep_tag`: no command except `/profile` changes the routing tag.
- `no_skip_rows_deliver_min`, `consent_rows`, `core_commitment_runtime`: in rows marked "no", nothing is generated before the minimum number of prompts has been delivered, whatever the user overrides. In rows "with explicit consent", generating below the minimum needs both `/off` and consent.

Invariants 2 and 3 follow almost directly from the definition of `Conforms`. Their value is that they state the requirement in one place, where the checker and later edits of the spec are held to it. Invariant 1 and the counting invariant are the ones that need real induction.

## The transcript checker

`extract_trace.py` only observes: header values, type tags, commands, and three markers (generation, explanation, `/off` offer). The markers are guessed from the wording unless the turn carries `<!-- cf: gen explain offer -->`. All checking is done in Lean by replaying the trace through `userStep` and `assistantStep`. The checker reports:

- **violations**: override counts that differ from the spec; a user model updated without evidence, or before any prompt; generation before the target number of prompts, or without the kinds a row requires; prompts delivered while friction is off; above-threshold turns without an explanation and `/off` offer; malformed or missing type tags; missing header lines outside `/quiet`; a header that announces fewer prompts than the row minimum.
- **warnings**: Retrieval prompts (finding F1), more prompts in one turn than the target (portable prompt rule), fewer prompts than the previous turn under rule 2 (a proxy, because the target is not visible in transcripts), and re-routing without `/profile`.

Results on the current files:

| Transcript | Result |
|---|---|
| `demo_transcript.md` (current) | 1 violation: the answer to "Why did you keep asking…" has no header lines (finding F6). 1 warning: Retrieval kind (F1). |
| `demo_transcript.md` before PR 2 | 5 violations: the four mis-counted override headers (`0/1`, `0/2`, `0/3`, `1/4`, where the spec expects `0/3`, `0/4`, `0/5`, `1/6`) and F6. This is the counting bug that PR 2 fixed. |

Limits: the checker cannot see prompts hidden by `/quiet` or untagged questions, and cannot judge whether depth and calibration values are right. It checks only when they change and whether they are consistent.

## Inconsistencies found in SKILL.md

These are reported, not resolved. Where the spec had to choose, the choice is named in the source and can be changed.

- **F1. Retrieval friction.** Layer 3 lists four types (Planning, Justification, Evaluation, Integration). The examples and the demo transcript use `[pedagogical — Retrieval]`, and the portable prompt lists Retrieval as a fifth kind. *Spec:* five kinds. The checker warns on Retrieval.
- **F2. Minimum per turn or per task.** "Min. friction prompts" could mean per turn or per task. Layer 4 reduces friction "to the minimum required by Layer 1 routing", yet in the transcript turn 2 drops from 3 prompts to 1 under `creation/learning/high` (minimum 3). That only fits if the minimum is cumulative over the task. The portable prompt's "Ask at most the number of prompts the profile requires in one turn" reads the same number as a per-turn cap, which is a third reading. *Spec:* the minimum counts prompts delivered in the task before generation.
- **F3. `/off` against "Skip Layer 3: no".** `/off` turns friction off for the session, while the maximum and targeted rows say Layer 3 is not skipped if the user overrides. SKILL.md does not say which rule wins, or what counts as "explicit consent". *Spec:* under "no", `/off` is logged but prompts are still delivered until the minimum is reached. Under "with explicit consent", suppression needs `/off` plus consent.
- **F4. `/quiet` and typing.** "The typing requirement is non-negotiable", yet `/quiet` hides the type tags. `/quiet` is also "logged as an override" while override frequency counts prompts, so it is unclear whether `/quiet` changes the ratio. *Spec:* `/quiet` hides the tags from display only and does not change the ratio.
- **F5. States outside the Layer-4 rules.** No rule covers depth ≥ 2 with overconfidence, depth ≤ 1 with good calibration, underconfidence, or unknown values. "Maintain or increase" has no upper bound. *Spec:* keep the current target. Rule 2 allows any increase.
- **F6. Header on every turn.** The output template says every turn starts with the two header lines, but the demo answer to "Why did you keep asking…" has none. Either `/why`-type answers are exempt and the template should say so, or the transcript should show the header.
- **F7. `/profile` is listed among the overrides, but it changes the tag.** "Overrides do not change the routing tag", yet `/profile` exists to change it. It is also unspecified whether `/profile` is logged as an override and what happens to friction already planned. *Spec:* `/profile` re-routes, resets the target to the new minimum, and is not counted in the override ratio.
- **F8. Core commitment against consent rows.** The core commitment says no polished output without at least one typed prompt for `(creation, learning, *)`. The `(creation, learning, low)` row allows skipping Layer 3 "with explicit consent", so `/off` with consent before any prompt yields output with no prompt. `core_commitment_runtime` states this exception exactly. Either the commitment should name the exception, or that row should require at least one prompt before the skip.
- **F9. Rule 3 repetition and ties.** Rule 3 does not say whether the explanation and offer repeat on every turn above the threshold (the spec requires them on every turn, which may nag), or what to offer when friction is already off. "Higher-friction neighbour" has ties (several neighbours with 2 prompts). *Spec:* the first in a fixed order.
- **F10. Header timing (wording only).** "The header shows the count at the start of the turn" is consistent with the transcript (a `/skip` in the user's message is already counted in that reply's header, `1/6`) only if "start of the turn" means after the user's message. The spec reads it that way.
