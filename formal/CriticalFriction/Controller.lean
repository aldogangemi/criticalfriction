import CriticalFriction.Routing

/-!
# Layers 3–4: typed prompts, the session user model and the friction controller

What is formalised is the *decision logic around* the POLANYI++ heuristics, not the
heuristics. Whether a user's answer shows retrieval depth 2, or whether a question is
pedagogical rather than inferential, is judged by the model (b/m heuristics, informal);
here such judgements arrive as inputs (`UserMsg.answer`, `Prompt.stance`) and the spec
constrains what the controller does with them.

The spec is documentation and a test oracle. The prompt is not compiled from it.
-/

namespace CriticalFriction

/-! ## Design parameters

Every threshold of Layer 4 is a field of `Params`. SKILL.md: "These thresholds are set by
design judgment, not empirical calibration (Gangemi & Lucifora 2026, Section 5.2); treat
them as parameters of a study, not as findings." The invariants in `Invariants.lean` are
proved for *every* value of `Params`, so they hold whatever a study settles on. -/

structure Params where
  /-- DESIGN PARAMETER. Rule 1: depth ≥ `reduceDepth` and well-calibrated → reduce to the minimum. -/
  reduceDepth : Nat := 2
  /-- DESIGN PARAMETER. Rule 2: depth ≤ `holdDepth` and overconfident → maintain or increase. -/
  holdDepth   : Nat := 1
  /-- DESIGN PARAMETER. Rule 3: override ratio > `overNum / overDen` (0.6, strict) → explain and offer opt-out. -/
  overNum     : Nat := 3
  overDen     : Nat := 5
  /-- DESIGN PARAMETER. At most this many prompts in one turn; the routing minimum is reached
  over the turns of a task (F2). -/
  maxPerTurn  : Nat := 3
  /-- Top of the retrieval-depth scale (0 none, 1 partial, 2 substantial, 3 expert-level). -/
  maxDepth    : Nat := 3
  deriving Repr, Inhabited

def defaultParams : Params := {}

/-! ## Typed friction prompts (Layer 3) -/

inductive Dominant where
  | pedagogical | inferential
  deriving DecidableEq, Repr, Inhabited

/-- The friction type tag. A prompt cannot be built without one: the typing requirement
("A friction prompt without a type tag is a violation") holds by construction. -/
inductive Stance where
  | pedagogical | inferential
  | mixed (dominant : Dominant)
  deriving DecidableEq, Repr, Inhabited

/-- One tagged item. `subquestions` is how many questions it contains; it never affects
counting ("One prompt is one tagged item, whatever its sub-questions"). -/
structure Prompt where
  stance       : Stance
  kind         : Kind
  subquestions : Nat := 1
  deriving DecidableEq, Repr, Inhabited

/-- How many prompts a turn issues. -/
def countPrompts (ps : List Prompt) : Nat := ps.length

/-! ## The session user model (Layer 4) -/

inductive Calib where
  | over | well | under
  deriving DecidableEq, Repr, Inhabited

structure UserModel where
  /-- `none` is "?": no evidence yet. -/
  depth   : Option Nat
  calib   : Option Calib
  /-- Prompts skipped or overridden so far in the session. -/
  skipped : Nat
  /-- Prompts issued so far in the session. -/
  issued  : Nat
  deriving DecidableEq, Repr, Inhabited

def UserModel.init : UserModel := ⟨none, none, 0, 0⟩

/-- Override frequency above the threshold, in exact arithmetic:
`skipped / issued > overNum / overDen`. With no prompts issued it is false. -/
def overThreshold (P : Params) (m : UserModel) : Bool :=
  decide (P.overNum * m.issued < m.skipped * P.overDen)

/-- Rule 1 of Layer 4, as SKILL.md states it. -/
def rule1 (P : Params) (m : UserModel) : Prop :=
  ∃ d, m.depth = some d ∧ P.reduceDepth ≤ d ∧ m.calib = some .well

/-- Rule 2 of Layer 4, as SKILL.md states it. -/
def rule2 (P : Params) (m : UserModel) : Prop :=
  ∃ d, m.depth = some d ∧ d ≤ P.holdDepth ∧ m.calib = some .over

inductive Adjust where
  | reduceToMin     -- rule 1
  | holdOrIncrease  -- rule 2
  | keep            -- every state neither rule covers: friction stays as it is (F5)
  deriving DecidableEq, Repr

def adjust (P : Params) (m : UserModel) : Adjust :=
  match m.depth, m.calib with
  | some d, some .well => if P.reduceDepth ≤ d then .reduceToMin else .keep
  | some d, some .over => if d ≤ P.holdDepth then .holdOrIncrease else .keep
  | _, _ => .keep

/-- What Layer 4 allows as the new friction target (prompts planned before generation),
given the current one. -/
def allowedTarget (P : Params) (row : Row) (m : UserModel) (cur new : Nat) : Prop :=
  match adjust P m with
  | .reduceToMin    => new = row.minPrompts
  | .holdOrIncrease => cur ≤ new
  | .keep           => new = cur

/-! ## Controller state and user events -/

structure State where
  tag        : Tag
  model      : UserModel
  /-- Friction target for the current task: prompts planned before generation. -/
  target     : Nat
  /-- Prompts delivered (shown to the user) in the current task, answered or skipped. -/
  delivered  : Nat
  /-- Prompts of the last assistant turn still unanswered. -/
  pending    : Nat
  frictionOn : Bool
  /-- Explicit consent to skip Layer 3 (for rows "with explicit consent"). -/
  consent    : Bool
  quiet      : Bool
  deriving Repr, Inhabited

def State.init (t : Tag) : State :=
  { tag := t, model := .init, target := (route t).minPrompts, delivered := 0, pending := 0,
    frictionOn := true, consent := false, quiet := false }

inductive Command where
  | skip
  | off (consent : Bool)
  | on
  | quiet | verbose
  | profile (p : PartialTag)
  | why | status
  deriving Repr

inductive UserMsg where
  /-- An answer to the pending prompts. `depth` and `calib` are the evidence the model read
  from it (heuristic, informal); `none` = the answer gave no evidence on that dimension. -/
  | answer (depth : Option Nat) (calib : Option Calib)
  | command (c : Command)
  /-- The user starts a new task, which Layer 1 routes to `t`. -/
  | newTask (t : Tag)
  deriving Repr

/-- Friction may be suppressed only when the user turned it off and the routed row allows
skipping Layer 3 at this point (fixes F3 and F8):
* `always` (`(*, performance, low)`): at once;
* `withConsent`: only after the user confirmed `/off` and at least one typed prompt has been
  delivered in the task, so the core commitment holds;
* `never`: only once the routing minimum has been delivered; before that `/off` is logged,
  the cost is stated, and the remaining minimum prompts are still delivered. -/
def suppressionPermitted (s : State) : Bool :=
  !s.frictionOn &&
    match (route s.tag).skip with
    | .always      => true
    | .withConsent => s.consent && decide (1 ≤ s.delivered)
    | .never       => decide ((route s.tag).minPrompts ≤ s.delivered)

def userStep (P : Params) (s : State) : UserMsg → State
  | .answer d c =>
      { s with
        model := { s.model with
          depth := match d with
            | some x => some (min x P.maxDepth)
            | none   => s.model.depth
          calib := match c with
            | some x => some x
            | none   => s.model.calib }
        pending := 0 }
  | .command .skip =>
      { s with model := { s.model with skipped := s.model.skipped + s.pending }, pending := 0 }
  | .command (.off c) => { s with frictionOn := false, consent := s.consent || c }
  | .command .on      => { s with frictionOn := true }
  | .command .quiet   => { s with quiet := true }
  | .command .verbose => { s with quiet := false }
  | .command (.profile p) =>
      let t := applyProfile s.tag p
      { s with tag := t, target := (route t).minPrompts }
  | .command .why     => s
  | .command .status  => s
  | .newTask t =>
      { s with tag := t, target := (route t).minPrompts, delivered := 0, pending := 0 }

/-! ## Assistant turns -/

/-- The observable decisions of one assistant turn. -/
structure Turn where
  prompts       : List Prompt
  /-- Prompts suppressed by `/off`; they count as issued and as overridden. -/
  suppressed    : Nat := 0
  newTarget     : Nat
  reportsChange : Bool := false
  explainsWhy   : Bool := false
  offersOff     : Bool := false
  generates     : Bool := false
  deriving Repr

/-- The header lines of the output template, as the spec computes them at the start of the
turn (after the user's message, before this turn's prompts). -/
structure Header where
  tag     : Tag
  depth   : Option Nat
  calib   : Option Calib
  skipped : Nat
  issued  : Nat
  deriving DecidableEq, Repr

def headerOf (s : State) : Header :=
  ⟨s.tag, s.model.depth, s.model.calib, s.model.skipped, s.model.issued⟩

/-- A turn conforms to the controller in state `s` (the state at the start of the turn). -/
structure Conforms (P : Params) (s : State) (t : Turn) : Prop where
  /-- Layer 4 rules 1–2 (and "keep" elsewhere). -/
  target_ok   : allowedTarget P (route s.tag) s.model s.target t.newTarget
  /-- "Never silently drop friction. Calibration changes are reported to the user." -/
  not_silent  : t.newTarget ≠ s.target → t.reportsChange = true
  /-- Layer 4 rule 3: above the override threshold, explain and offer a session-level opt-out
  (unless friction is already off). -/
  overrides   : overThreshold P s.model = true → t.explainsWhy = true ∧ (t.offersOff = true ∨ s.frictionOn = false)
  /-- At most `maxPerTurn` prompts in one turn. -/
  per_turn    : countPrompts t.prompts ≤ P.maxPerTurn
  /-- Suppression happens only when permitted, and then nothing is delivered. -/
  suppress_ok : 0 < t.suppressed → suppressionPermitted s = true
  off_honoured : suppressionPermitted s = true → t.prompts = []
  /-- Generation only after the target number of prompts has been delivered, unless the
  user turned friction off where the row allows it. -/
  gen_guard   : t.generates = true → s.target ≤ s.delivered ∨ suppressionPermitted s = true

def assistantStep (s : State) (t : Turn) : State :=
  { s with
    target    := t.newTarget
    delivered := s.delivered + countPrompts t.prompts
    pending   := countPrompts t.prompts
    model     := { s.model with
      issued  := s.model.issued + countPrompts t.prompts + t.suppressed
      skipped := s.model.skipped + t.suppressed } }

/-- States the controller can reach from a fresh session through user messages and
conforming assistant turns. -/
inductive Reachable (P : Params) : State → Prop where
  | init (t : Tag) : Reachable P (State.init t)
  | user {s : State} (m : UserMsg) : Reachable P s → Reachable P (userStep P s m)
  | assistant {s : State} (t : Turn) : Reachable P s → Conforms P s t → Reachable P (assistantStep s t)

end CriticalFriction
