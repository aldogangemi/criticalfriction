import CriticalFriction
import CriticalFriction.Trace

open CriticalFriction Trace

/-- `cfcheck TRACE...`: replay each trace through the spec (default design parameters).
Exit code 1 if any violation is found. -/
def main (args : List String) : IO UInt32 := do
  if args.isEmpty then
    IO.eprintln "usage: cfcheck TRACE [TRACE...]   (make traces with scripts/extract_trace.py)"
    return 2
  let mut bad := false
  for path in args do
    let src ← IO.FS.readFile path
    let fs := check defaultParams src
    let nv := (fs.filter (·.severity == .violation)).length
    let nw := fs.length - nv
    IO.println s!"{path}: {nv} violation(s), {nw} warning(s)"
    for f in fs do
      let tag := if f.severity == .violation then "VIOLATION" else "warning"
      IO.println s!"  line {f.line}: {tag}: {f.msg}"
    if nv > 0 then bad := true
  return if bad then 1 else 0
