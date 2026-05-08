# Implementation Plan: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Status**: Planning Phase  
**EPIC**: Fix security vulnerability where --clearenv leaks parent environment variables  

---

## Overview

This document outlines the technical strategy for implementing the --clearenv environment isolation feature. It is structured into phases with clear dependencies and success criteria.

---

## Phase 1: Foundation & Data Structures

**Duration**: 1-2 days  
**Dependencies**: None  
**Deliverables**: Core data structures, option parsing

### 1.1: Define SetEnv Entry Structure

**What**: Create struct for holding KEY=VALUE pairs from --setenv options

**Why**: Need to accumulate multiple --setenv options before constructing environment vector

**How**:
```c
struct setenv_entry {
  char *key;
  char *value;
  // linked list pointers via DEFINE_LINKED_LIST
};
```

**Success Criteria**:
- Structure compiles
- Can create, populate, and iterate entries
- Memory allocated via xcalloc

---

### 1.2: Add Validation Functions

**What**: Implement `validate_setenv_format()` to check KEY=VALUE syntax

**Why**: Detect invalid --setenv early at parse time with clear error messages

**Functions**:
- `validate_setenv_format(const char *entry)` → bool
- `parse_key(const char *entry)` → char*
- `parse_value(const char *entry)` → char*

**Success Criteria**:
- Rejects "=VALUE" (missing key)
- Rejects "KEY" (missing value)
- Rejects "KEY SPACE=VALUE" (invalid key chars)
- Rejects "123KEY=VALUE" (key starts with digit)
- Accepts "KEY=" (empty value)
- Error messages are clear

---

### 1.3: Add Environment Vector Builder

**What**: Implement `build_environment_vector()` that constructs char** array for execve()

**Why**: Convert accumulated --setenv entries into format required by execve()

**Function**:
```c
char **build_environment_vector(struct setenv_entry *list, gint count);
```

**Algorithm**:
1. Allocate array: xcalloc(count+1, sizeof(char*))
2. Iterate linked list, populate "KEY=VALUE" strings
3. Null-terminate: array[count] = NULL
4. Return pointer

**Success Criteria**:
- Correctly formats all entries as KEY=VALUE
- Null-terminated
- Memory allocated via xcalloc
- No leaks (OS cleanup on exec)

---

## Phase 2: Option Parsing

**Duration**: 1 day  
**Dependencies**: Phase 1  
**Deliverables**: Parse --clearenv and --setenv options

### 2.1: Add --clearenv Flag Parsing

**What**: Detect --clearenv in argument list and set flag

**Why**: Need to know whether to use execve with isolated env or execvp normally

**Change Location**: Main argument parsing loop in bubblewrap.c

**Implementation**:
```c
gboolean opt_clearenv = FALSE;

// In option parsing:
if (strcmp(argv[i], "--clearenv") == 0) {
  opt_clearenv = TRUE;
  continue;
}
```

**Success Criteria**:
- --clearenv flag recognized
- Flag persists through parsing
- Works with other flags
- No impact on existing flags

---

### 2.2: Connect --setenv Parsing to Data Structure

**What**: When --setenv encountered, validate and add to linked list

**Why**: Accumulate all variables before exec

**Change Location**: Existing --setenv handling in bubblewrap.c

**Implementation**:
```c
if (strcmp(argv[i], "--setenv") == 0) {
  const char *entry = argv[++i];
  
  // Validate format
  if (!validate_setenv_format(entry)) {
    g_error("invalid --setenv format: %s", entry);
  }
  
  // Parse and create entry
  char *key = parse_key(entry);
  char *value = parse_value(entry);
  struct setenv_entry *new = xcalloc(1, sizeof(*new));
  new->key = xstrdup(key);
  new->value = xstrdup(value);
  linked_list_prepend(&setenv_list, new);
  num_setenv++;
}
```

**Success Criteria**:
- All --setenv entries collected
- Invalid entries rejected with clear error
- Process exits with usage() on error
- Multiple --setenv options accumulated

---

## Phase 3: Execution Mechanism

**Duration**: 1-2 days  
**Dependencies**: Phase 1, Phase 2  
**Deliverables**: execvp to execve switching, PATH resolution

### 3.1: Implement PATH Resolution

**What**: When --clearenv used with non-absolute program path, search PATH in parent environment

**Why**: Child won't have PATH variable, can't search; must resolve in parent

**Function**:
```c
char *resolve_program_path(const char *program);
```

**Algorithm**:
1. If program contains '/': return as-is (absolute path)
2. Get parent's PATH environment variable
3. Search each directory for executable
4. Return resolved absolute path or NULL if not found

**Success Criteria**:
- Absolute paths passthrough unchanged
- Non-absolute paths searched in parent PATH
- Returns NULL if program not found
- Handles empty PATH gracefully

---

### 3.2: Implement Conditional Execution

**What**: Use execve() when --clearenv set, execvp() otherwise

**Why**: execve() accepts custom environment; execvp() inherits current

**Change Location**: Main exec() call in bubblewrap.c (around line 2200+)

**Implementation**:
```c
if (opt_clearenv) {
  // Build isolated environment
  char **envp = build_environment_vector(setenv_list, num_setenv);
  
  // Resolve program path
  char *resolved = resolve_program_path(argv[0]);
  if (!resolved) {
    g_error("program not found: %s", argv[0]);
  }
  
  // Execute with isolated environment
  execve(resolved, argv, envp);
  g_error("execve failed: %s", g_strerror(errno));
} else {
  // Default: use execvp (unchanged behavior)
  execvp(argv[0], argv);
  g_error("execvp failed: %s", g_strerror(errno));
}
```

**Success Criteria**:
- execve() used when --clearenv specified
- execvp() used when --clearenv not specified
- No change to normal path
- Both branches handle errors properly

---

### 3.3: Backward Compatibility Verification

**What**: Ensure no code path changed when --clearenv not used

**Why**: Must not break existing bubblewrap functionality

**Verification**:
- Diff shows no changes to execvp() path
- All existing tests pass unchanged
- New tests only for --clearenv feature

**Success Criteria**:
- 100% of existing tests pass
- No new failures in existing behavior
- Commit history shows isolated changes

---

## Phase 4: Testing

**Duration**: 2-3 days  
**Dependencies**: Phase 1-3  
**Deliverables**: Comprehensive test suite with 10+ tests

### 4.1: Unit Tests

Add tests to `tests/test-clearenv.sh` (or equivalent):

#### Test 1: Empty Environment
```bash
# No parent env vars visible with --clearenv
export PARENT_VAR=hidden
bwrap --clearenv /bin/sh -c 'test -z $PARENT_VAR'
```

#### Test 2: Isolation with 50 Variables
```bash
# Stress test: many parent vars
for i in {1..50}; do
  export VAR_$i="value_$i"
done
bwrap --clearenv /bin/sh -c 'env | wc -l' # should be 0 or very small
```

#### Test 3: Single --setenv
```bash
# Explicitly set variable visible
bwrap --clearenv --setenv TEST=hello /bin/sh -c 'grep TEST' <<< $'TEST=hello'
```

#### Test 4: Multiple --setenv
```bash
# All explicit variables visible
bwrap --clearenv --setenv A=1 --setenv B=2 /bin/sh -c 'env | grep -E "^(A|B)="'
```

#### Test 5: LD_* Variables Cleared
```bash
# Special variables not leaked
export LD_PRELOAD=/lib/hook.so
bwrap --clearenv /bin/sh -c 'test -z $LD_PRELOAD'
```

#### Test 6: PATH Variable Cleared
```bash
# PATH not visible
export PATH=/bin:/usr/bin
bwrap --clearenv /bin/sh -c 'test -z $PATH'
```

#### Test 7: Duplicate Keys (Last Wins)
```bash
# Last --setenv KEY=VAL wins
bwrap --clearenv --setenv X=first --setenv X=second /bin/sh -c 'grep "^X=second$"'
```

#### Test 8: Empty Value
```bash
# Empty values allowed
bwrap --clearenv --setenv EMPTY= /bin/sh -c 'grep "^EMPTY=$"'
```

#### Test 9: Default Behavior Unchanged
```bash
# Without --clearenv, environment inherited
export MYVAR=visible
bwrap /bin/sh -c 'grep "^MYVAR=visible$"'
```

#### Test 10: Flag Combinations
```bash
# --clearenv works with other flags
bwrap --clearenv --proc /proc --unshare-pid --setenv X=1 /bin/sh -c 'test $X = 1'
```

#### Test 11: Invalid --setenv Format
```bash
# Invalid format rejected with error
bwrap --clearenv --setenv NOEQSIGN=value /bin/sh 2>&1 | grep -i "invalid"
```

### 4.2: Integration Tests

Verify interaction with other bubblewrap features:
- Combine with --as-pid-1
- Combine with filesystem isolation
- Combine with user namespace
- Combine with capability dropping

### 4.3: Edge Case Tests

- Very long environment variable names
- Very long values (stress memory)
- Special characters in values
- Unicode in values

---

## Phase 5: Documentation & Polish

**Duration**: 1 day  
**Dependencies**: Phase 1-4  
**Deliverables**: Code comments, man page updates, commit message

### 5.1: Code Comments

Add comments explaining:
- SetEnv entry structure purpose
- Validation logic
- PATH resolution algorithm
- execve/execvp switching logic

### 5.2: Man Page Updates

Update `bwrap.1` or bwrap.xml:
```
--clearenv
    Do not inherit environment variables from parent process.
    Child process environment is empty unless variables are
    explicitly set via --setenv.
```

### 5.3: Commit Message

```
Fix --clearenv environment variable leak

Previously, --clearenv did not properly isolate environment variables.
Parent process environment was still visible to child processes,
defeating the security intent.

This fix implements proper environment isolation:
- When --clearenv is specified, child process gets only explicitly
  set variables via --setenv
- Implemented using execve() with custom environment vector
- Backward compatible: default behavior unchanged

Implements proper isolation for issue #725 and #1.
```

---

## Success Criteria Summary

| Category | Criteria | Verification |
|----------|----------|--------------|
| **Isolation** | Zero parent env visible with --clearenv | Test 1, 2, 5, 6 pass |
| **Explicit Variables** | All --setenv variables visible | Test 3, 4 pass |
| **Special Variables** | LD_*, PATH, HOME cleared | Test 5, 6 pass |
| **Backward Compatibility** | Default behavior unchanged | Test 9, existing tests pass |
| **Combinations** | Works with other flags | Test 10, integration tests pass |
| **Error Handling** | Invalid input rejected | Test 11 passes |
| **Test Coverage** | ≥10 tests added | All 11 base tests + edge cases |
| **Memory Safety** | No leaks or corruption | valgrind clean |
| **Code Quality** | No impact on non---clearenv paths | Diff review shows isolation |

---

## Risk Analysis & Mitigation

| Risk | Impact | Mitigation |
|------|--------|-----------|
| **Regressions in existing code** | HIGH | All existing tests must pass unchanged |
| **Memory leaks** | HIGH | Use xcalloc; run valgrind |
| **Invalid PATH resolution** | MEDIUM | Test with absolute, relative, missing paths |
| **Performance impact** | LOW | execve vs execvp similar cost |
| **Backward compatibility break** | HIGH | Default path unchanged; feature is new flag |

---

## Timeline

- **Week 1**:
  - Days 1-2: Phase 1 (data structures)
  - Days 3-5: Phase 2 (parsing)

- **Week 2**:
  - Days 1-3: Phase 3 (execution)
  - Days 4-5: Phase 4 (testing)

- **Week 3**:
  - Days 1: Phase 5 (documentation)
  - Days 2-5: Bug fixes, iteration, final validation

**Total**: ~15 days for implementation and testing

---

## Rollback Plan

If critical issues discovered:
1. Revert commits to main branch
2. Keep --clearenv flag parsing disabled
3. Return to execution of regular execvp()
4. Feature reverts to non-functional state (same as before fix)
5. Users can continue with default behavior

---

## Sign-Off

Implementation follows specification strictly. Design reviewed against Principle 4 (Security as Core Concern) from project constitution. Uses proven execve() mechanism, not novel isolation approach. Clear threat model: environment variable leak, nothing more.

Ready for implementation phase.
