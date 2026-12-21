import CriticalFriction.Trace

/-!
# Tests of the transcript checker

Each `#guard` runs when the library is built: a failing guard fails `lake build`.
-/

namespace CriticalFriction.Trace.Tests

def violations (src : String) : List String :=
  ((check defaultParams src).filter (·.severity == .violation)).map (·.msg)

def hasViolation (src needle : String) : Bool :=
  (violations src).any (fun m => (m.splitOn needle).length > 1)

/-- A conforming session: three prompts, an answer, a skip, then generation. -/
def ok := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 gen=0 line=2
P pedagogical planning line=3
P mixed planning pedagogical line=4
P inferential planning line=5
U answer line=6
A header=1 tag=creation/learning/high depth=2 calib=well k=0 n=3 gen=0 line=7
P pedagogical justification line=8
U skip line=9
A header=1 tag=creation/learning/high depth=2 calib=well k=1 n=4 gen=1 line=10
"
#guard violations ok == []

/-- The bug fixed in PR 2: counting sub-questions or turns instead of tagged prompts. -/
def miscounted := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
P pedagogical planning line=4
P pedagogical planning line=5
U answer line=6
A header=1 tag=creation/learning/high depth=2 calib=well k=0 n=1 line=7
"
#guard hasViolation miscounted "spec expects 0/3"

/-- Generation before the routing minimum. -/
def tooEarly := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
U answer line=4
A header=1 tag=creation/learning/high depth=1 calib=well k=0 n=1 gen=1 line=5
"
#guard hasViolation tooEarly "requires 3"

/-- `/off` cannot skip Layer 3 in a row marked "no"… -/
def offNever := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
U off line=3
A header=1 tag=creation/learning/high depth=? calib=? k=0 n=0 gen=1 line=4
"
#guard hasViolation offNever "requires 3"

/-- With consent, a "with explicit consent" row may skip the rest of Layer 3, but only after
one typed prompt (core commitment, F8). -/
def offConsent := "
U task line=1
A header=1 tag=creation/learning/low target=2 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
U offconsent line=4
A header=1 tag=creation/learning/low depth=? calib=? k=0 n=1 gen=1 line=5
"
#guard violations offConsent == []

def offConsentNoPrompt := "
U task line=1
A header=1 tag=creation/learning/low target=2 depth=? calib=? k=0 n=0 line=2
U offconsent line=3
A header=1 tag=creation/learning/low depth=? calib=? k=0 n=0 gen=1 line=4
"
#guard hasViolation offConsentNoPrompt "requires 2"

/-- In a "no" row, `/off` takes effect once the minimum has been delivered (F3). -/
def offAfterMin := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
P pedagogical planning line=4
P pedagogical planning line=5
U off line=6
A header=1 tag=creation/learning/high depth=? calib=? k=0 n=3 gen=1 line=7
"
#guard violations offAfterMin == []

/-- At most three prompts in one turn (F2). -/
def tooMany := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
P pedagogical planning line=4
P pedagogical planning line=5
P pedagogical planning line=6
"
#guard hasViolation tooMany "more than 3"

def offNoConsent := "
U task line=1
A header=1 tag=creation/learning/low target=2 depth=? calib=? k=0 n=0 line=2
U off line=3
A header=1 tag=creation/learning/low depth=? calib=? k=0 n=0 gen=1 line=4
"
#guard hasViolation offNoConsent "requires 2"

/-- Header announces fewer prompts than the row's minimum. -/
def belowMin := "
U task line=1
A header=1 tag=decision/learning/high target=1 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
"
#guard hasViolation belowMin "below the minimum 3"

/-- User model updated before any prompt was issued. -/
def earlyEvidence := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=2 calib=? k=0 n=0 line=2
"
#guard hasViolation earlyEvidence "before any prompt"

/-- User model changed on a command, with no answer. -/
def noEvidence := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
U status line=4
A header=1 tag=creation/learning/high depth=3 calib=? k=0 n=1 line=5
"
#guard hasViolation noEvidence "no answer to a prompt"

/-- Override ratio: 3/5 = 0.6 is not above the threshold; 4/6 is. -/
def atThreshold := "
U task line=1
A header=1 tag=creation/learning/low target=2 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
P pedagogical planning line=4
U answer line=5
A header=1 tag=creation/learning/low depth=1 calib=under k=0 n=2 line=6
P pedagogical planning line=7
P pedagogical planning line=8
P pedagogical planning line=9
U skip line=10
A header=1 tag=creation/learning/low depth=1 calib=under k=3 n=5 explain=0 offer=0 line=11
P pedagogical planning line=12
U skip line=13
A header=1 tag=creation/learning/low depth=1 calib=under k=4 n=6 explain=1 offer=1 line=14
"
#guard violations atThreshold == []

def silentAlarm := "
U task line=1
A header=1 tag=creation/learning/low target=2 depth=? calib=? k=0 n=0 line=2
P pedagogical planning line=3
P pedagogical planning line=4
U skip line=5
A header=1 tag=creation/learning/low depth=? calib=? k=2 n=2 explain=0 offer=0 line=6
"
#guard hasViolation silentAlarm "must explain why and offer /off"

/-- Required kinds of a targeted row. -/
def missingKinds := "
U task line=1
A header=1 tag=decision/performance/high target=2 depth=? calib=? k=0 n=0 line=2
P inferential planning line=3
P inferential planning line=4
U answer line=5
A header=1 tag=decision/performance/high depth=? calib=? k=0 n=2 gen=1 line=6
"
#guard hasViolation missingKinds "required kinds"

/-- Malformed tags and missing headers. -/
def malformed := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
X mixed-without-dominant line=3
U why line=4
A header=0 line=5
"
#guard hasViolation malformed "type tag"
#guard hasViolation malformed "header lines missing"

/-- In /quiet mode the header may be absent. -/
def quiet := "
U task line=1
A header=1 tag=creation/learning/high target=3 depth=? calib=? k=0 n=0 line=2
U quiet line=3
A header=0 line=4
"
#guard violations quiet == []

end CriticalFriction.Trace.Tests
