import CriticalFriction.Controller

/-!
# Invariants of the controller

All theorems quantify over every `P : Params`, so they do not depend on the values chosen for
the design thresholds. Routing theorems (totality, no conflicts, core commitment, ambiguity
resolution) are in `Routing.lean`.
-/

namespace CriticalFriction

/-! ## Counting -/

/-- One tagged prompt counts as one, whatever its number of sub-questions. -/
theorem count_ignores_subquestions (ps : List Prompt) (f : Prompt → Nat) :
    countPrompts (ps.map fun p => { p with subquestions := f p }) = countPrompts ps := by
  simp [countPrompts]

/-- `/skip` on a turn with several prompts skips each of them. -/
theorem skip_counts_each (P : Params) (s : State) :
    (userStep P s (.command .skip)).model.skipped = s.model.skipped + s.pending := rfl

/-- Suppressed prompts count both as issued and as overridden. -/
theorem suppressed_counted (s : State) (t : Turn) :
    (assistantStep s t).model.issued = s.model.issued + countPrompts t.prompts + t.suppressed ∧
    (assistantStep s t).model.skipped = s.model.skipped + t.suppressed := ⟨rfl, rfl⟩

/-! ## Inductive invariant: the override ratio is a ratio -/

/-- Skipped prompts plus unanswered ones never exceed the prompts issued. -/
theorem skipped_pending_le_issued {P : Params} {s : State} (h : Reachable P s) :
    s.model.skipped + s.pending ≤ s.model.issued := by
  induction h with
  | init t => simp [State.init, UserModel.init]
  | user m _ ih =>
    rename_i s
    cases m with
    | answer d c => simp [userStep]; omega
    | newTask t => simp [userStep]; omega
    | command c =>
      cases c <;> simp [userStep] <;> omega
  | assistant t _ _ ih =>
    simp [assistantStep, countPrompts]; omega

/-- The override frequency lies in [0, 1]. -/
theorem skipped_le_issued {P : Params} {s : State} (h : Reachable P s) :
    s.model.skipped ≤ s.model.issued := by
  have := skipped_pending_le_issued h; omega

/-- Rule 3 can never fire before any prompt has been issued. -/
theorem no_override_alarm_without_prompts {P : Params} {s : State} (h : Reachable P s)
    (h0 : s.model.issued = 0) : overThreshold P s.model = false := by
  have := skipped_le_issued h
  have hs : s.model.skipped = 0 := by omega
  simp [overThreshold, h0, hs]

/-! ## Friction never drops below the task-type minimum -/

/-- Inductive invariant: the friction target is never below the routing minimum. -/
theorem target_ge_min {P : Params} {s : State} (h : Reachable P s) :
    (route s.tag).minPrompts ≤ s.target := by
  induction h with
  | init t => simp [State.init]
  | user m _ ih =>
    cases m with
    | answer d c => simpa [userStep] using ih
    | newTask t => simp [userStep]
    | command c => cases c <;> simp [userStep] <;> first | exact ih | omega
  | assistant t _ hc ih =>
    rename_i s
    have hta := hc.target_ok
    simp only [assistantStep]
    unfold allowedTarget at hta
    split at hta <;> omega

/-- **Invariant 1.** Whatever Layer 4 decides, a conforming turn never sets friction below
the minimum of the task type. -/
theorem friction_never_below_min {P : Params} {s : State} {t : Turn}
    (h : Reachable P s) (hc : Conforms P s t) :
    (route s.tag).minPrompts ≤ t.newTarget := by
  have := target_ge_min (h.assistant t hc)
  simpa [assistantStep] using this

/-- Rule 1 and rule 2 never apply together, and `adjust` follows them: there is no
conflict between the Layer-4 rules. -/
theorem rules_disjoint (P : Params) (m : UserModel) : ¬ (rule1 P m ∧ rule2 P m) := by
  rintro ⟨⟨d, hd, _, hc⟩, ⟨d', hd', _, hc'⟩⟩
  rw [hc] at hc'; cases hc'

theorem adjust_rule1 (P : Params) (m : UserModel) (h : rule1 P m) : adjust P m = .reduceToMin := by
  obtain ⟨d, hd, hle, hc⟩ := h
  simp [adjust, hd, hc, hle]

theorem adjust_rule2 (P : Params) (m : UserModel) (h : rule2 P m) : adjust P m = .holdOrIncrease := by
  obtain ⟨d, hd, hle, hc⟩ := h
  simp [adjust, hd, hc, hle]

theorem adjust_other (P : Params) (m : UserModel) (h1 : ¬ rule1 P m) (h2 : ¬ rule2 P m) :
    adjust P m = .keep := by
  unfold adjust
  split
  · rename_i d hd hc; split
    · exact absurd ⟨d, hd, by assumption, hc⟩ h1
    · rfl
  · rename_i d hd hc; split
    · exact absurd ⟨d, hd, by assumption, hc⟩ h2
    · rfl
  · rfl

/-- **Invariant 2.** With retrieval depth ≤ 1 and overconfidence, friction is never lowered. -/
theorem overconfident_never_lowers {P : Params} {s : State} {t : Turn}
    (hc : Conforms P s t) (h2 : rule2 P s.model) :
    s.target ≤ t.newTarget := by
  have hta := hc.target_ok
  unfold allowedTarget at hta
  rw [adjust_rule2 P s.model h2] at hta
  exact hta

/-- With depth ≥ 2 and good calibration, friction goes to the minimum, and not lower. -/
theorem wellcalibrated_reduces_to_min {P : Params} {s : State} {t : Turn}
    (hc : Conforms P s t) (h1 : rule1 P s.model) :
    t.newTarget = (route s.tag).minPrompts := by
  have hta := hc.target_ok
  unfold allowedTarget at hta
  rw [adjust_rule1 P s.model h1] at hta
  exact hta

/-- **Invariant 3.** Above the override threshold the assistant always explains why the
friction is there and offers a session-level opt-out (unless friction is already off). -/
theorem high_overrides_explain_and_offer {P : Params} {s : State} {t : Turn}
    (hc : Conforms P s t) (h : overThreshold P s.model = true) :
    t.explainsWhy = true ∧ (t.offersOff = true ∨ s.frictionOn = false) :=
  hc.overrides h

/-- Every change of friction is reported. -/
theorem never_silent {P : Params} {s : State} {t : Turn}
    (hc : Conforms P s t) (h : t.newTarget ≠ s.target) : t.reportsChange = true :=
  hc.not_silent h

/-! ## Overrides and the routing tag -/

/-- Overrides do not change the routing tag: only `/profile` and a new task do. -/
theorem overrides_keep_tag (P : Params) (s : State) (c : Command)
    (hc : ∀ p, c ≠ .profile p) : (userStep P s (.command c)).tag = s.tag := by
  cases c with
  | profile p => exact absurd rfl (hc p)
  | _ => rfl

theorem answers_keep_tag (P : Params) (s : State) (d : Option Nat) (c : Option Calib) :
    (userStep P s (.answer d c)).tag = s.tag := rfl

/-! ## Generation guard -/

/-- In rows that never skip Layer 3 (maximum and targeted profiles), a conforming turn
generates only after the task's minimum number of prompts has been delivered, whatever
overrides the user gave. -/
theorem no_skip_rows_deliver_min {P : Params} {s : State} {t : Turn}
    (h : Reachable P s) (hc : Conforms P s t)
    (hn : (route s.tag).skip = .never) (hg : t.generates = true) :
    (route s.tag).minPrompts ≤ s.delivered := by
  have hmin := target_ge_min h
  rcases hc.gen_guard hg with hd | hp
  · omega
  · simp [suppressionPermitted, hn] at hp; exact hp.2

/-- In rows "with explicit consent", generation below the minimum needs `/off`, the user's
confirmation, and at least one delivered prompt. -/
theorem consent_rows {P : Params} {s : State} {t : Turn}
    (h : Reachable P s) (hc : Conforms P s t)
    (hn : (route s.tag).skip = .withConsent) (hg : t.generates = true) :
    (route s.tag).minPrompts ≤ s.delivered ∨
      (s.frictionOn = false ∧ s.consent = true ∧ 1 ≤ s.delivered) := by
  have hmin := target_ge_min h
  rcases hc.gen_guard hg with hd | hp
  · left; omega
  · right; simp [suppressionPermitted, hn] at hp; exact hp

/-- Core commitment, end to end, with no exception: for `(creation, learning, *)` and
`(*, learning, high)` tasks, a conforming turn never generates before at least one typed
prompt has been delivered, whatever the user overrides. -/
theorem core_commitment_runtime {P : Params} {s : State} {t : Turn}
    (h : Reachable P s) (hc : Conforms P s t) (hg : t.generates = true)
    (htag : (s.tag.family = .creation ∧ s.tag.context = .learning) ∨
            (s.tag.context = .learning ∧ s.tag.stakes = .high)) :
    1 ≤ s.delivered := by
  have h1 := core_commitment s.tag htag
  have hmin := target_ge_min h
  have hns : (route s.tag).skip ≠ .always := by
    intro ha; have := (skip_always_iff s.tag).mp ha
    rcases htag with ⟨_, hc'⟩ | ⟨hc', _⟩ <;> rw [this.1] at hc' <;> cases hc'
  cases hsk : (route s.tag).skip with
  | always => exact absurd hsk hns
  | never => have := no_skip_rows_deliver_min h hc hsk hg; omega
  | withConsent =>
    rcases consent_rows h hc hsk hg with hd | ⟨_, _, hd⟩ <;> omega

/-- No turn asks more than `maxPerTurn` prompts. -/
theorem per_turn_cap {P : Params} {s : State} {t : Turn} (hc : Conforms P s t) :
    countPrompts t.prompts ≤ P.maxPerTurn := hc.per_turn

end CriticalFriction
