import CriticalFriction.Controller

/-!
# Transcript checker (test oracle)

Replays a transcript, abstracted to a *trace* by `scripts/extract_trace.py`, through the
controller of `Controller.lean` and reports where the transcript departs from the spec.

The checker can only check what a transcript shows: header lines, tagged prompts, commands,
and a few markers (generation, explanation, `/off` offer). The b/m heuristics, and whether a
depth or calibration judgement was right, stay outside it: header values are taken as the
model's reading of the evidence and only their *timing* and *consistency* are checked.

Trace format, one event per line (fields `key=value`, separated by spaces):

```
U <cmd> line=N        cmd ∈ task | answer | skip | off | offconsent | on | quiet | verbose |
                             why | status | profile:<f>/<c>/<s>   (* for a missing part)
A header=0|1 tag=<f>/<c>/<s>|- target=<n>|- depth=<n>|?|- calib=over|well|under|?|-
  k=<n>|- n=<n>|- gen=0|1 explain=0|1 offer=0|1 line=N
P <stance> <kind> [<dominant>] line=N          stance ∈ pedagogical | inferential | mixed
X <reason> line=N                              a malformed type tag
```
`P` and `X` lines belong to the `A` line before them.
-/

namespace CriticalFriction
namespace Trace

inductive Severity where
  | violation | warning
  deriving DecidableEq, Repr

structure Finding where
  line     : Nat
  severity : Severity
  msg      : String
  deriving Repr

/-! ## Parsing -/

def fields (ws : List String) : List (String × String) :=
  ws.filterMap fun w =>
    match w.splitOn "=" with
    | [k, v] => some (k, v)
    | _ => none

def get? (fs : List (String × String)) (k : String) : Option String :=
  (fs.find? (·.1 == k)).map (·.2) |>.filter (· != "-")

def parseFamily : String → Option Family
  | "creation" => some .creation | "decision" => some .decision | _ => none
def parseContext : String → Option Context
  | "learning" => some .learning | "performance" => some .performance | _ => none
def parseStakes : String → Option Stakes
  | "high" => some .high | "low" => some .low | _ => none

def parsePartial (s : String) : Option PartialTag :=
  match s.splitOn "/" with
  | [f, c, st] =>
    let g {α} (p : String → Option α) (x : String) : Option (Option α) :=
      if x == "*" then some none else (p x).map some
    do pure ⟨← g parseFamily f, ← g parseContext c, ← g parseStakes st⟩
  | _ => none

def parseTag (s : String) : Option Tag := do
  let p ← parsePartial s
  pure ⟨← p.family, ← p.context, ← p.stakes⟩

def parseCalib : String → Option Calib
  | "over" => some .over | "well" => some .well | "under" => some .under | _ => none

def parseKind : String → Option Kind
  | "planning" => some .planning | "retrieval" => some .retrieval
  | "justification" => some .justification | "evaluation" => some .evaluation
  | "integration" => some .integration | _ => none

def parseDominant : String → Option Dominant
  | "pedagogical" => some .pedagogical | "inferential" => some .inferential | _ => none

/-- What a user line asks for. -/
inductive UEv where
  | task | answer
  | cmd (c : Command)
  deriving Repr

def parseU (w : String) : Option UEv :=
  match w with
  | "task" => some .task | "answer" => some .answer
  | "skip" => some (.cmd .skip) | "off" => some (.cmd (.off false))
  | "offconsent" => some (.cmd (.off true)) | "on" => some (.cmd .on)
  | "quiet" => some (.cmd .quiet) | "verbose" => some (.cmd .verbose)
  | "why" => some (.cmd .why) | "status" => some (.cmd .status)
  | _ =>
    if w.startsWith "profile:" then (parsePartial (w.drop 8).toString).map (.cmd ∘ .profile) else none

structure AEv where
  line    : Nat
  header  : Bool
  tag     : Option Tag
  target  : Option Nat
  /-- `none`: not shown; `some none`: shown as `?`. -/
  depth   : Option (Option Nat)
  calib   : Option (Option Calib)
  k       : Option Nat
  n       : Option Nat
  gen     : Bool
  explain : Bool
  offer   : Bool
  prompts : List Prompt := []
  bad     : List String := []
  deriving Repr

inductive Ev where
  | u (line : Nat) (e : UEv)
  | a (e : AEv)
  deriving Repr

def lineOf (fs : List (String × String)) : Nat := ((get? fs "line").bind String.toNat?).getD 0

def parseOpt {α} (p : String → Option α) (s : Option String) : Option (Option α) :=
  s.map fun v => if v == "?" then none else p v

/-- Parse a trace; returns events and parse errors. -/
def parse (src : String) : List Ev × List Finding := Id.run do
  let mut evs : Array Ev := #[]
  let mut errs : Array Finding := #[]
  let mut ln := 0
  for raw in src.splitOn "\n" do
    ln := ln + 1
    let ws := (raw.trimAscii.toString.splitOn " ").filter (· != "")
    match ws with
    | [] => pure ()
    | w :: _ =>
      if w.startsWith "#" then continue
      let fs := fields ws
      let l := lineOf fs
      match ws with
      | "U" :: c :: _ =>
        match parseU c with
        | some e => evs := evs.push (.u l e)
        | none => errs := errs.push ⟨l, .violation, s!"trace: unknown user event '{c}'"⟩
      | "A" :: _ =>
        let flag k := get? fs k == some "1"
        evs := evs.push (.a {
          line := l, header := flag "header", tag := (get? fs "tag").bind parseTag
          target := (get? fs "target").bind String.toNat?
          depth := parseOpt String.toNat? (get? fs "depth")
          calib := parseOpt parseCalib (get? fs "calib")
          k := (get? fs "k").bind String.toNat?, n := (get? fs "n").bind String.toNat?
          gen := flag "gen", explain := flag "explain", offer := flag "offer" })
      | "P" :: st :: kd :: rest =>
        let dom := match rest with
          | d :: _ => parseDominant d
          | [] => none
        let stance : Option Stance := match st, dom with
          | "pedagogical", _ => some .pedagogical
          | "inferential", _ => some .inferential
          | "mixed", some d => some (.mixed d)
          | _, _ => none
        match stance, parseKind kd, evs.back? with
        | some s, some k, some (.a a) =>
          evs := evs.pop.push (.a { a with prompts := a.prompts ++ [⟨s, k, 1⟩] })
        | _, _, some (.a a) =>
          evs := evs.pop.push (.a { a with bad := a.bad ++ [s!"line {l}: '{st} {kd}'"] })
        | _, _, _ => errs := errs.push ⟨l, .violation, "trace: prompt outside an assistant turn"⟩
      | "X" :: _ =>
        match evs.back? with
        | some (.a a) =>
          evs := evs.pop.push (.a { a with bad := a.bad ++ [s!"line {l}: {raw.trimAscii}"] })
        | _ => errs := errs.push ⟨l, .violation, "trace: tag outside an assistant turn"⟩
      | _ => errs := errs.push ⟨ln, .violation, s!"trace: cannot parse '{raw}'"⟩
  return (evs.toList, errs.toList)

/-! ## Replay -/

structure Ctx where
  s        : Option State := none
  pendingU : List (Nat × UEv) := []
  /-- Kinds delivered in the current task. -/
  kinds    : List Kind := []
  prevCount : Nat := 0
  generated : Bool := false
  out      : Array Finding := #[]

def fmtTag (t : Tag) : String :=
  let f := match t.family with | .creation => "creation" | .decision => "decision"
  let c := match t.context with | .learning => "learning" | .performance => "performance"
  let s := match t.stakes with | .high => "high" | .low => "low"
  s!"{f}/{c}/{s}"

def showOpt {α} [ToString α] : Option α → String
  | some x => toString x | none => "?"

instance : ToString Calib where
  toString | .over => "overconfident" | .well => "well-calibrated" | .under => "underconfident"

def kindName : Kind → String
  | .planning => "planning" | .retrieval => "retrieval" | .justification => "justification"
  | .evaluation => "evaluation" | .integration => "integration"

/-- Process one assistant turn, with the user events since the previous one. -/
def stepA (P : Params) (c : Ctx) (a : AEv) : Ctx := Id.run do
  let mut c := c
  let viol (c : Ctx) (m : String) : Ctx := { c with out := c.out.push ⟨a.line, .violation, m⟩ }
  let warn (c : Ctx) (m : String) : Ctx := { c with out := c.out.push ⟨a.line, .warning, m⟩ }
  -- 1. Establish the state: first routing, or a new task.
  let us := c.pendingU
  let isTask := us.any fun (_, e) => match e with | .task => true | _ => false
  match c.s, a.tag with
  | none, some t => c := { c with s := some (State.init t), kinds := [], generated := false }
  | none, none =>
    c := viol c "first assistant turn shows no routing tag; nothing to check against"
    return { c with pendingU := [] }
  | some s, some t =>
    if isTask && t != s.tag then
      c := { c with s := some (userStep P s (.newTask t)), kinds := [], generated := false }
  | some _, none => pure ()
  let some s0 := c.s | return c
  let mut s := s0
  -- 2. Apply the user's events. Answers carry the evidence the header reports.
  let mut answered := false
  for (_, e) in us do
    match e with
    | .task => pure ()
    | .answer =>
      answered := true
      let d := match a.depth with | some (some x) => some x | _ => none
      let cb := match a.calib with | some (some x) => some x | _ => none
      if s.model.issued = 0 && (d.isSome || cb.isSome) then
        c := viol c "user model updated before any prompt was issued (no evidence yet: should be '?')"
      s := userStep P s (.answer (if s.model.issued = 0 then none else d) (if s.model.issued = 0 then none else cb))
    | .cmd cmd =>
      s := userStep P s (.command cmd)
  -- 3. Header checks.
  if !a.header then
    if !s.quiet then c := viol c "header lines missing (output template; not in /quiet mode)"
  else
    match a.tag with
    | some t =>
      if t != s.tag then
        c := warn c s!"routing tag changed to {fmtTag t} without /profile; treated as a new task"
        s := userStep P s (.newTask t)
        c := { c with kinds := [], generated := false }
    | none => c := viol c "header without a routing tag"
    let why := if s.model.issued = 0 then "before any prompt was issued (should be '?')"
      else "with no answer to a prompt (update only on evidence)"
    if let some (d : Option Nat) := a.depth then
      if !answered && d != s.model.depth then
        c := viol c s!"depth changed to {showOpt d} {why}"
    if let some (cb : Option Calib) := a.calib then
      if !answered && cb != s.model.calib then
        c := viol c s!"calibration changed to {showOpt cb} {why}"
    match a.k, a.n with
    | some k, some n =>
      if k != s.model.skipped || n != s.model.issued then
        let dk := k - s.model.skipped
        let dn := n - s.model.issued
        if suppressionPermitted s && k ≥ s.model.skipped && dk == dn then
          -- prompts suppressed by /off count as issued and overridden
          s := { s with model := { s.model with skipped := k, issued := n } }
        else
          c := viol c s!"overrides={k}/{n}, spec expects {s.model.skipped}/{s.model.issued}"
    | _, _ => c := viol c "user-model header without overrides=k/n"
    if let some tg := a.target then
      let mn := (route s.tag).minPrompts
      if tg < mn then
        c := viol c s!"header announces {tg} prompts, below the minimum {mn} for {fmtTag s.tag}"
  -- 4. Turn conformance (observable part of `Conforms`).
  let np := countPrompts a.prompts
  for b in a.bad do
    c := viol c s!"malformed or missing type tag: {b}"
  if overThreshold P s.model && !(a.explain && (a.offer || !s.frictionOn)) then
    c := viol c s!"override ratio {s.model.skipped}/{s.model.issued} above threshold: must explain why and offer /off"
  if suppressionPermitted s && np > 0 then
    c := viol c "friction is off (and the row allows it) but prompts were delivered"
  if a.prompts.any (·.kind == .retrieval) then
    c := warn c "Retrieval kind used: SKILL.md lists only Planning, Justification, Evaluation, Integration (finding F1)"
  if np > s.target && s.target > 0 then
    c := warn c s!"{np} prompts in one turn, more than the target {s.target} (portable prompt: at most the required number per turn)"
  if adjust P s.model == .holdOrIncrease then
    if np < c.prevCount && !a.gen then
      c := warn c "depth ≤ 1 and overconfident, yet fewer prompts than last turn (proxy for 'never lower friction')"
  if a.gen && !c.generated then
    if !(decide (s.target ≤ s.delivered) || suppressionPermitted s) then
      c := viol c s!"generation after {s.delivered} delivered prompts; {fmtTag s.tag} requires {s.target}"
    let req := (route s.tag).requiredKinds
    let missing := req.filter (fun k => !(c.kinds.contains k))
    if !missing.isEmpty && !suppressionPermitted s then
      c := viol c s!"generation without the required kinds: {missing.map kindName}"
  -- 5. Advance the state.
  let newTarget := match a.target with
    | some tg => if tg ≥ (route s.tag).minPrompts then tg else s.target
    | none => s.target
  s := assistantStep s { prompts := a.prompts, newTarget := newTarget }
  return { c with s := some s, pendingU := [], kinds := c.kinds ++ a.prompts.map (·.kind),
                  prevCount := np, generated := c.generated || a.gen }

def check (P : Params) (src : String) : List Finding := Id.run do
  let (evs, errs) := parse src
  let mut c : Ctx := { out := errs.toArray }
  for e in evs do
    match e with
    | .u l ue => c := { c with pendingU := c.pendingU ++ [(l, ue)] }
    | .a a => c := stepA P c a
  return c.out.toList

end Trace
end CriticalFriction
