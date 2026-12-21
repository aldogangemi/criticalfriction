/-!
# Layer 1: task analysis and routing

Formalises the routing table of `SKILL.md` (section "Layer 1 — Task analysis and routing").
The table itself is a design parameter (Gangemi & Lucifora 2026, Section 5.2): the
theorems below check its *form* (total, no overlapping rows, core commitment respected),
not whether the numbers are right.
-/

namespace CriticalFriction

inductive Family where
  | creation | decision
  deriving DecidableEq, Repr, Inhabited

inductive Context where
  | learning | performance
  deriving DecidableEq, Repr, Inhabited

inductive Stakes where
  | high | low
  deriving DecidableEq, Repr, Inhabited

/-- A routing tag `(family, context, stakes)`. -/
structure Tag where
  family  : Family
  context : Context
  stakes  : Stakes
  deriving DecidableEq, Repr, Inhabited

def allTags : List Tag :=
  [ ⟨.creation, .learning, .high⟩,    ⟨.creation, .learning, .low⟩,
    ⟨.creation, .performance, .high⟩, ⟨.creation, .performance, .low⟩,
    ⟨.decision, .learning, .high⟩,    ⟨.decision, .learning, .low⟩,
    ⟨.decision, .performance, .high⟩, ⟨.decision, .performance, .low⟩ ]

theorem mem_allTags (t : Tag) : t ∈ allTags := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> decide

/-- Friction profiles, in the order of the table ("maximum" … "minimal"). -/
inductive Profile where
  | maximum | high | targeted | minimal
  deriving DecidableEq, Repr, Inhabited

/-- The column "Skip Layer 3 if user overrides". -/
inductive SkipPolicy where
  | never        -- "no"
  | withConsent  -- "with explicit consent"
  | always       -- "yes"
  deriving DecidableEq, Repr, Inhabited

/-- Friction kinds: the five Layer-3 types of SKILL.md (Retrieval added to the list, F1). -/
inductive Kind where
  | planning | retrieval | justification | evaluation | integration
  deriving DecidableEq, Repr, Inhabited

/-- A row pattern: `none` is the wildcard `*`. -/
structure Pattern where
  family  : Option Family
  context : Option Context
  stakes  : Option Stakes
  deriving DecidableEq, Repr

def Pattern.matches (p : Pattern) (t : Tag) : Bool :=
  (p.family.all (· == t.family)) && (p.context.all (· == t.context)) &&
  (p.stakes.all (· == t.stakes))

structure Row where
  pattern       : Pattern
  profile       : Profile
  /-- "Min. friction prompts" (DESIGN PARAMETER). -/
  minPrompts    : Nat
  /-- Kinds named in the cell, e.g. "2 (justification + evaluation)". -/
  requiredKinds : List Kind
  skip          : SkipPolicy
  deriving Repr

/-- The routing table of SKILL.md, row by row and in the same order.
DESIGN PARAMETERS: `minPrompts`, `profile`, `skip`. The last two rows are the ones SKILL.md
adds "by analogy with the neighbouring rows"; they are not in the article. -/
def table : List Row :=
  [ ⟨⟨some .creation, some .learning, some .high⟩,    .maximum,  3, [], .never⟩,
    ⟨⟨some .creation, some .learning, some .low⟩,     .high,     2, [], .withConsent⟩,
    ⟨⟨some .decision, some .learning, some .high⟩,    .maximum,  3, [], .never⟩,
    ⟨⟨some .decision, some .performance, some .high⟩, .targeted, 2, [.justification, .evaluation], .never⟩,
    ⟨⟨none,           some .performance, some .low⟩,  .minimal,  0, [], .always⟩,
    ⟨⟨some .decision, some .learning, some .low⟩,     .high,     2, [.planning, .justification], .withConsent⟩,
    ⟨⟨some .creation, some .performance, some .high⟩, .targeted, 2, [.justification, .evaluation], .never⟩ ]

def matchingRows (t : Tag) : List Row := table.filter (·.pattern.matches t)

/-- Fallback used only if the table were not total; `route_total` shows it is never used. -/
def fallbackRow : Row := ⟨⟨none, none, none⟩, .maximum, 3, [], .never⟩

/-- Routing: the unique matching row. -/
def route (t : Tag) : Row := (matchingRows t).headD fallbackRow

/-- Totality and absence of conflicts in one statement: every tag matches exactly one row. -/
theorem route_unique (t : Tag) : (matchingRows t).length = 1 := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> decide

theorem route_total (t : Tag) : matchingRows t ≠ [] := by
  intro h; have := route_unique t; rw [h] at this; contradiction

/-- The routed row really is a row of the table that matches the tag. -/
theorem route_matches (t : Tag) : (route t).pattern.matches t = true := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> decide

/-- The required kinds never exceed the minimum number of prompts. -/
theorem requiredKinds_fit (t : Tag) : (route t).requiredKinds.length ≤ (route t).minPrompts := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> decide

/-- Core commitment of SKILL.md: tasks routed `(creation, learning, *)` or
`(*, learning, high)` get at least one friction prompt before generation. -/
theorem core_commitment (t : Tag)
    (h : (t.family = .creation ∧ t.context = .learning) ∨
         (t.context = .learning ∧ t.stakes = .high)) :
    1 ≤ (route t).minPrompts := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> simp_all <;> decide

/-- Only `(*, performance, low)` may skip Layer 3 unconditionally. -/
theorem skip_always_iff (t : Tag) :
    (route t).skip = .always ↔ (t.context = .performance ∧ t.stakes = .low) := by
  cases t with
  | mk f c s => cases f <;> cases c <;> cases s <;> decide

/-- Profiles are ordered as the table reads: more friction, at least as many prompts. -/
def Profile.rank : Profile → Nat
  | .maximum => 3 | .high => 2 | .targeted => 1 | .minimal => 0

def profileMonotoneCheck : Bool :=
  allTags.all fun t => allTags.all fun u =>
    !(decide ((route u).profile.rank ≤ (route t).profile.rank)) ||
      decide ((route u).minPrompts ≤ (route t).minPrompts)

theorem profileMonotoneCheck_true : profileMonotoneCheck = true := by decide

theorem profile_monotone (t u : Tag) (h : (route u).profile.rank ≤ (route t).profile.rank) :
    (route u).minPrompts ≤ (route t).minPrompts := by
  have := List.all_eq_true.mp profileMonotoneCheck_true t (mem_allTags t)
  have := List.all_eq_true.mp this u (mem_allTags u)
  simpa [h] using this

/-! ## Ambiguous tags and `/profile` with partial forms -/

/-- A partially known tag: `none` means the dimension is ambiguous / not given. -/
abbrev PartialTag := Pattern

def completions (p : PartialTag) : List Tag := allTags.filter p.matches

def SkipPolicy.strictness : SkipPolicy → Nat
  | .never => 2 | .withConsent => 1 | .always => 0

/-- Friction score used to pick the higher-friction neighbour: minimum prompts first, then
the stricter skip policy, then the number of required kinds (tie-break, F9). -/
def Row.score (r : Row) : Nat := r.minPrompts * 9 + r.skip.strictness * 3 + r.requiredKinds.length

/-- "If a tag is still ambiguous, route to the higher-friction neighbour": among the
completions, take the one with the highest score (remaining ties: the first in `allTags`). -/
def resolveAmbiguous (p : PartialTag) : Tag :=
  (completions p).foldl
    (fun best t => if (route best).score < (route t).score then t else best)
    ((completions p).headD default)

def allPartialTags : List PartialTag := Id.run do
  let fs : List (Option Family)  := [none, some .creation, some .decision]
  let cs : List (Option Context) := [none, some .learning, some .performance]
  let ss : List (Option Stakes)  := [none, some .high, some .low]
  let mut out := []
  for f in fs do
    for c in cs do
      for s in ss do
        out := ⟨f, c, s⟩ :: out
  return out

theorem mem_allPartialTags (p : PartialTag) : p ∈ allPartialTags := by
  cases p with
  | mk f c s =>
    rcases f with _ | f <;> rcases c with _ | c <;> rcases s with _ | s <;>
      (try cases f) <;> (try cases c) <;> (try cases s) <;> decide

def resolveIsHighest (p : PartialTag) : Bool :=
  p.matches (resolveAmbiguous p) &&
  (completions p).all (fun t => (route t).minPrompts ≤ (route (resolveAmbiguous p)).minPrompts)

set_option maxRecDepth 4000 in
theorem resolveIsHighest_all : allPartialTags.all resolveIsHighest = true := by decide

/-- The resolved tag is a completion of the ambiguous one and has at least as many
minimum prompts as every other completion. -/
theorem resolve_higher_friction (p : PartialTag) (t : Tag) (ht : p.matches t = true) :
    p.matches (resolveAmbiguous p) = true ∧
    (route t).minPrompts ≤ (route (resolveAmbiguous p)).minPrompts := by
  have h := List.all_eq_true.mp resolveIsHighest_all p (mem_allPartialTags p)
  simp only [resolveIsHighest, Bool.and_eq_true, List.all_eq_true] at h
  refine ⟨h.1, ?_⟩
  have := h.2 t (by simp [completions, List.mem_filter, mem_allTags, ht])
  simpa using this

/-- `/profile` with a partial form keeps the current value of the missing dimensions. -/
def applyProfile (cur : Tag) (p : PartialTag) : Tag :=
  ⟨p.family.getD cur.family, p.context.getD cur.context, p.stakes.getD cur.stakes⟩

theorem applyProfile_keeps (cur : Tag) (p : PartialTag) :
    (p.family = none → (applyProfile cur p).family = cur.family) ∧
    (p.context = none → (applyProfile cur p).context = cur.context) ∧
    (p.stakes = none → (applyProfile cur p).stakes = cur.stakes) := by
  refine ⟨?_, ?_, ?_⟩ <;> intro h <;> simp [applyProfile, h]

end CriticalFriction
