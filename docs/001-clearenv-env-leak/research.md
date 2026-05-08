# Research Findings: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Status**: Completed  

---

## R1: execve() vs execvp() Execution Model

**Question**: How should bubblewrap transition from execvp() to execve() when --clearenv is used?

**Decision**: Use execve() with custom environment vector when --clearenv is specified; preserve execvp() path for normal case.

**Rationale**:
- `execvp()`: searches PATH, uses current process environment (inherited by child)
- `execve()`: direct path required, accepts explicit environment vector (child gets only what we provide)
- When --clearenv NOT set: use current execvp() behavior (backward compatible)
- When --clearenv IS set: use execve() with constructed environment (provides isolation)

**Implementation Impact**: 
- Must accumulate all --setenv options before exec() call
- Must detect whether PATH search needed (if first argument contains '/')
- If no '/' and --clearenv set, must provide explicit PATH or program lookup strategy

**Recommendation**: When --clearenv used with non-absolute path:
- Option A: Require absolute path (strict approach, user must specify path)
- Option B: Search PATH manually in parent process, pass absolute path to execve()

**Selected**: Option B (search PATH in parent) - More usable; maintains intuitive behavior where `bwrap --clearenv bash` works without full `/bin/bash`

---

## R2: Data Structure for --setenv Accumulation

**Question**: How to accumulate multiple --setenv options before building environment?

**Decision**: Use linked list with DEFINE_LINKED_LIST macro pattern (already used in bubblewrap for other option accumulation).

**Rationale**:
- Bubblewrap already uses linked lists for capabilities, seccomp filters, etc.
- Linked list is memory-efficient for variable-length option lists
- Matches project coding patterns and conventions
- Simple to iterate through for environment vector construction

**Implementation Pattern**:
```c
struct setenv_entry {
  char *key;
  char *value;
  DEFINE_LINKED_LIST(struct setenv_entry);
};

// During option parsing: accumulate into linked list
// Before exec: iterate list, construct environ array
```

**Edge Cases**:
- Duplicate keys: Last --setenv KEY=VAL wins (override behavior)
- Empty value (--setenv KEY=): Allowed; creates variable with empty string
- Missing '=' in --setenv: Parse as KEY with no value; treat as error (strict validation per clarify phase)

---

## R3: Environment Vector Construction

**Question**: How to build the envp[] array passed to execve()?

**Decision**: Allocate array sized for (num_setenv_entries + 1) to hold pointers, then call execve().

**Implementation Approach**:
1. Count entries in --setenv linked list → `num_env`
2. Allocate pointer array: `char **envp = xcalloc(num_env + 1, sizeof(char*))`
3. Iterate linked list, populate: `envp[i] = "KEY=VALUE"` format
4. Null-terminate: `envp[num_env] = NULL`
5. Call: `execve(program, argv, envp)`

**Memory Management**: Use project's xcalloc (fatal on failure), no explicit free needed (exec replaces process).

**Environment Format**: Standard POSIX format "NAME=value" (single string per variable).

---

## R4: Flag Combination Logic

**Question**: How does --clearenv interact with other flags?

**Decision**: --clearenv is orthogonal; works with all other flags.

**Interactions**:
- `--clearenv --setenv X=Y`: Child sees only X (correct)
- `--clearenv --proc /proc`: Child sees isolated proc AND isolated env (compound isolation)
- `--clearenv --as-pid-1`: Child is PID 1 with isolated env (strongest isolation)
- `--clearenv --ro-bind /`: Filesystem still mounted; env still isolated (orthogonal)

**No special handling needed**: --clearenv flag just controls exec() mechanism, doesn't interact with namespace/mount flags.

---

## R5: Error Handling Strategy

**Question**: What errors can occur and how to handle them?

**Decision**: Use project's fatal-on-error allocation model plus explicit validation for user input.

**Error Scenarios**:
1. **Memory allocation failure**: `xcalloc` handles (exits with fatal error)
2. **Invalid --setenv format**: Detect during option parsing, call `usage()` and exit
3. **Program not found** (with --clearenv): execve() returns ENOENT, handled by existing error handling
4. **Too many environment variables**: Covered by xcalloc fatal on failure

**Validation Points**:
- --setenv format: must contain '=' (KEY=VALUE)
- --setenv KEY: must not be empty string
- --setenv =VALUE: error (missing key)

---

## R6: Testing Strategy

**Question**: What tests to add?

**Decision**: Add 10+ tests covering isolation, variables, edge cases, and compatibility.

**Test Categories**:
1. **Isolation Tests** (3 tests):
   - 10 parent vars → none visible with --clearenv
   - 50 parent vars → none visible (stress test)
   - Parent var modifications → not reflected in child

2. **Explicit Variable Tests** (2 tests):
   - Single --setenv visible in child
   - Multiple --setenv all visible

3. **Special Variable Tests** (2 tests):
   - LD_* variables cleared
   - PATH/HOME/USER cleared

4. **Edge Case Tests** (2 tests):
   - --clearenv with no --setenv (empty environment)
   - --clearenv with --setenv containing empty value

5. **Backward Compatibility** (1 test):
   - Without --clearenv, current behavior unchanged

6. **Flag Combination Tests** (1 test):
   - --clearenv with --proc, --unshare-pid, etc.

**Total**: 11 tests covering all success criteria

---

## R7: Code Location & Scope

**Question**: Where in bubblewrap.c to implement the changes?

**Decision**: Modify execution path around execvp() call (approximately line 2200+ in current bubblewrap.c).

**Changes Needed**:
1. Add option parsing for --clearenv detection
2. Add linked list definition for --setenv entries
3. Add environment vector construction function
4. Conditionally use execve() instead of execvp()
5. Add function: `build_environment_vector()`
6. Add function: `validate_setenv_format()`

**Backward Compatibility**: Existing execvp() path unchanged when --clearenv not specified.

---

## R8: PATH Resolution Strategy

**Question**: How to resolve program path when --clearenv eliminates PATH?

**Decision**: Search PATH in parent process before calling execve().

**Logic**:
- When --clearenv used with non-absolute program path:
  1. Get parent's PATH environment variable (before clearing)
  2. Search directories in PATH for program executable
  3. Pass absolute resolved path to execve()
  4. If not found: error (program not found)
- When --clearenv used with absolute path: use directly
- When --clearenv NOT used: use execvp() (existing behavior)

**Implementation**: Reuse existing path search patterns from codebase if available, or implement simple search.

---

## Summary

All research questions resolved. Technical approach is clear:
- Use execve() with constructed environment for --clearenv
- Use linked list for --setenv accumulation
- Strict validation of --setenv format  
- Solve PATH resolution in parent before exec
- Add 11 tests covering all scenarios
- No backward compatibility concerns

Ready for Phase 1: Design & Contracts
