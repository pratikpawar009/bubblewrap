# Implementation Tasks: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Status**: Task Generation  
**Feature**: Fix --clearenv Environment Leak (#725, #1)  
**Branch**: bugfix/001-clearenv-env-leak  

---

## Feature Overview

Fix critical security vulnerability where `--clearenv` flag fails to isolate environment variables. Parent process environment variables leak to child processes through `/proc/1/environ`, defeating the security intent.

**Success Criteria**:
- SC1: Zero parent environment variables visible with --clearenv
- SC2: All --setenv variables present in child
- SC3: Backward compatible (100% existing tests pass)
- SC4: No side effects with other flags
- SC5: ≥10 new tests covering isolation, variables, edge cases
- SC6: Memory safe, no valgrind errors

---

## Phase 1: Foundation & Data Structures

**Duration**: 1-2 days  
**Dependencies**: None  
**Status**: Ready for implementation

### Setup & Preparation

- [ ] T001 Create SetEnv entry structure in bubblewrap.c
  - Define `struct setenv_entry` with key/value fields
  - Add DEFINE_LINKED_LIST declaration for linked list support
  - Location: bubblewrap.c (top section with other struct definitions)
  - Success: Struct compiles, can allocate and populate entries

- [ ] T002 Implement validate_setenv_format() function in bubblewrap.c
  - Validate "KEY=VALUE" format
  - Reject "=VALUE" (missing key)
  - Reject "KEY" (missing value)  
  - Reject invalid key characters (spaces, digits at start)
  - Location: bubblewrap.c (utility functions section)
  - Success: All format validation cases pass

- [ ] T003 Implement parse_key() and parse_value() helper functions in bubblewrap.c
  - parse_key(): Extract key from "KEY=VALUE" string
  - parse_value(): Extract value from "KEY=VALUE" string
  - Use xstrdup() for memory allocation
  - Location: bubblewrap.c (utility functions section)
  - Success: Functions correctly parse and return components

- [ ] T004 Implement build_environment_vector() function in bubblewrap.c
  - Allocate char** array for execve() environment
  - Iterate linked list of setenv_entry items
  - Build "KEY=VALUE" strings via snprintf()
  - Null-terminate array
  - Location: bubblewrap.c (main execution section)
  - Success: Correct environment vector format, null-terminated, no leaks

---

## Phase 2: Option Parsing

**Duration**: 1 day  
**Dependencies**: Phase 1  
**Status**: Ready for implementation

### Flag & Option Parsing

- [ ] T005 Add --clearenv flag detection in argument parsing loop in bubblewrap.c
  - Add global: `gboolean opt_clearenv = FALSE;`
  - Add linked list: `struct setenv_entry *setenv_list = NULL;`
  - Add counter: `gint num_setenv = 0;`
  - Detect "--clearenv" in argv and set flag
  - Location: bubblewrap.c (option parsing section, ~line 1200-1800)
  - Success: Flat detected, persists through parsing, no impact on other flags

- [ ] T006 Connect --setenv parsing to linked list accumulation in bubblewrap.c
  - Hook into existing --setenv handling
  - Call validate_setenv_format() on argument
  - Parse key and value
  - Create new setenv_entry via xcalloc
  - Prepend to linked list
  - Increment counter
  - Call g_error() on validation failure
  - Location: bubblewrap.c (option parsing, --setenv handler)
  - Success: All --setenv entries accumulated, invalid entries rejected with error

---

## Phase 3: Execution Mechanism

**Duration**: 1-2 days  
**Dependencies**: Phase 1, Phase 2  
**Status**: Ready for implementation

### Process Execution & Isolation

- [ ] T007 Implement resolve_program_path() function in bubblewrap.c
  - If program contains '/': return as-is (absolute path)
  - Get parent's PATH environment (before clearing)
  - Search each directory in PATH for executable
  - Return resolved absolute path or NULL on not found
  - Location: bubblewrap.c (execution section)
  - Success: Absolute paths pass through, relative paths searched, NULL on not found

- [ ] T008 Modify main execution logic to conditionally use execve() vs execvp() in bubblewrap.c
  - At exec() call location (around line 2200+)
  - Check if opt_clearenv is set
  - If set:
    - Build environment vector via build_environment_vector()
    - Resolve program path via resolve_program_path()
    - Call execve(resolved, argv, envp)
    - Error on NULL path (program not found)
  - If not set: Call execvp() (unchanged behavior)
  - Location: bubblewrap.c (main exec() section)
  - Success: execve() used when --clearenv set, execvp() otherwise, both branch error handling

- [ ] T009 Verify backward compatibility - no changes to default execution path in bubblewrap.c
  - Review diff to confirm normal execvp() path completely unchanged
  - Verify no new code in non---clearenv path
  - Ensure opt_clearenv correctly gates all new logic
  - Location: Code review checkpoint
  - Success: 100% of existing code path identical when --clearenv not used

---

## Phase 4: Testing

**Duration**: 2-3 days  
**Dependencies**: Phase 1-3  
**Status**: Ready for implementation

### Unit & Integration Tests

- [ ] T010 Create tests/test-clearenv.sh test suite file
  - New test file for all clearenv tests
  - Source existing test infrastructure (libtest.sh, libtest-core.sh)
  - Define test functions: test_isolation_*, test_variables_*, etc.
  - Location: tests/test-clearenv.sh
  - Success: File created, basic test infrastructure in place

- [ ] T011 Implement Test 1: Empty environment isolation in tests/test-clearenv.sh
  - Parent has PARENT_VAR=hidden
  - Run: bwrap --clearenv /bin/sh -c 'test -z $PARENT_VAR'
  - Verify parent variable not visible
  - Success: Test passes (no parent env visible)

- [ ] T012 Implement Test 2: Isolation stress test with 50+ variables in tests/test-clearenv.sh
  - Export 50+ different parent environment variables
  - Run: bwrap --clearenv /bin/sh -c 'env | wc -l'
  - Verify count is 0 or minimal
  - Location: tests/test-clearenv.sh
  - Success: Test passes (no parent env visible at scale)

- [ ] T013 Implement Test 3: Single --setenv variable visibility in tests/test-clearenv.sh
  - Run: bwrap --clearenv --setenv TEST=hello /bin/sh -c 'test "$TEST" = hello'
  - Verify explicitly set variable visible
  - Location: tests/test-clearenv.sh
  - Success: Test passes (explicit var visible)

- [ ] T014 Implement Test 4: Multiple --setenv variables visibility in tests/test-clearenv.sh
  - Run: bwrap --clearenv --setenv A=1 --setenv B=2 /bin/sh -c 'test "$A" = 1 && test "$B" = 2'
  - Verify all explicit variables visible
  - Location: tests/test-clearenv.sh
  - Success: Test passes (all explicit vars visible)

- [ ] T015 Implement Test 5: LD_* variables clearing in tests/test-clearenv.sh
  - Parent has export LD_PRELOAD=/lib/hook.so
  - Run: bwrap --clearenv /bin/sh -c 'test -z "$LD_PRELOAD"'
  - Verify LD_* variables cleared
  - Location: tests/test-clearenv.sh
  - Success: Test passes (LD_* cleared)

- [ ] T016 Implement Test 6: PATH variable clearing in tests/test-clearenv.sh
  - Parent has PATH=/bin:/usr/bin
  - Run: bwrap --clearenv /bin/sh -c 'test -z "$PATH"'
  - Verify PATH cleared
  - Location: tests/test-clearenv.sh
  - Success: Test passes (PATH cleared)

- [ ] T017 Implement Test 7: Duplicate key override (last wins) in tests/test-clearenv.sh
  - Run: bwrap --clearenv --setenv X=first --setenv X=second /bin/sh -c 'test "$X" = second'
  - Verify last value used
  - Location: tests/test-clearenv.sh
  - Success: Test passes (last value wins)

- [ ] T018 Implement Test 8: Empty value support in tests/test-clearenv.sh
  - Run: bwrap --clearenv --setenv EMPTY= /bin/sh -c 'test -z "$EMPTY"'
  - Verify empty value accepted
  - Location: tests/test-clearenv.sh
  - Success: Test passes (empty value works)

- [ ] T019 Implement Test 9: Default behavior unchanged (without --clearenv) in tests/test-clearenv.sh
  - Parent has MYVAR=visible
  - Run: bwrap /bin/sh -c 'test "$MYVAR" = visible'
  - Verify parent environment inherited when --clearenv not used
  - Location: tests/test-clearenv.sh
  - Success: Test passes (backward compatibility maintained)

- [ ] T020 Implement Test 10: Flag combinations (--clearenv with --proc, --unshare-pid) in tests/test-clearenv.sh
  - Run: bwrap --clearenv --proc /proc --unshare-pid --setenv X=1 /bin/sh -c 'test "$X" = 1'
  - Verify --clearenv works with other isolation flags
  - Location: tests/test-clearenv.sh
  - Success: Test passes (flag combinations work)

- [ ] T021 Implement Test 11: Invalid --setenv format rejection in tests/test-clearenv.sh
  - Run: bwrap --clearenv --setenv NOEQSIGN /bin/sh 2>&1
  - Verify error message indicates invalid format
  - Run: bwrap --clearenv --setenv =NOKEY /bin/sh 2>&1
  - Verify error on missing key
  - Location: tests/test-clearenv.sh
  - Success: Tests pass (invalid formats rejected with clear errors)

- [ ] T022 Add edge case tests for environment variable handling in tests/test-clearenv.sh
  - Test very long variable names
  - Test very long values (stress memory)
  - Test special characters in values
  - Test Unicode in values
  - Location: tests/test-clearenv.sh
  - Success: All edge cases handled correctly

---

## Phase 5: Documentation & Polish

**Duration**: 1 day  
**Dependencies**: Phase 1-4  
**Status**: Ready for implementation

### Code Documentation & Versioning

- [ ] T023 Add code comments to SetEnv functions in bubblewrap.c
  - Document SetEnv struct purpose and fields
  - Document validate_setenv_format() validation logic
  - Document parse_key() and parse_value() parsing
  - Document build_environment_vector() construction algorithm
  - Location: bubblewrap.c (above each function/struct)
  - Success: Functions documented with clear purpose and behavior

- [ ] T024 Add code comments to execution logic in bubblewrap.c
  - Document opt_clearenv flag purpose
  - Document conditional execve() vs execvp() logic
  - Document resolve_program_path() algorithm
  - Location: bubblewrap.c (execution section)
  - Success: Execution mechanism clearly documented

- [ ] T025 Update man page / bwrap.xml with --clearenv flag documentation
  - Add --clearenv flag description
  - Add --setenv interaction documentation
  - Add example usage
  - Location: bwrap.xml (or generated man page)
  - Success: Man page updated, flag documented for users

- [ ] T026 Create comprehensive commit message for feature
  - Summary: "Fix --clearenv environment variable leak"
  - Body: Explain the vulnerability, solution, backward compatibility
  - Body: Reference issue #725, #1
  - Reference: Implementation sections (exec changes, validation, etc.)
  - Location: Git commit message
  - Success: Clear, informative commit message with context

- [ ] T027 Run full test suite to verify no regressions
  - Run existing bubblewrap tests
  - Run new test-clearenv.sh tests
  - Verify all tests pass
  - Location: meson setup build && cd build && ninja test
  - Success: All tests pass, no regressions detected

---

## Cross-Phase Validation

### Backward Compatibility Checkpoint

- [ ] T028 Verify 100% of existing tests pass unchanged
  - Run full existing test suite
  - Document that no tests were modified
  - Location: Test execution checkpoint
  - Success: All existing tests pass without modification

### Memory Safety & Security Checkpoint

- [ ] T029 Run valgrind on test suite to verify memory safety
  - Run: valgrind --leak-check=full meson test
  - Verify no memory leaks
  - Verify no use-after-free errors
  - Location: Code quality checkpoint
  - Success: No valgrind errors reported

### Code Quality Checkpoint

- [ ] T030 Review code diff for isolation of changes
  - Verify all changes gated behind opt_clearenv flag
  - Verify default path completely unchanged
  - Verify no side effects on other code
  - Location: Code review checkpoint
  - Success: Changes properly isolated, no unintended effects

---

## Dependency Graph

```
Phase 1 (T001-T004): Foundation
    ↓
Phase 2 (T005-T006): Parsing [depends on Phase 1]
    ↓
Phase 3 (T007-T009): Execution [depends on Phase 1-2]
    ↓
Phase 4 (T010-T022): Testing [depends on Phase 1-3]
    ↓
Phase 5 (T023-T030): Documentation & Validation [depends on Phase 1-4]
```

---

## Parallel Execution Opportunities

### Parallel within Phase 1
- T002, T003, T004 can be implemented in parallel (independent utility functions)

### Parallel within Phase 4
- T011-T021 (individual test implementations) can be created in parallel

### Parallel within Phase 5  
- T023, T024 (code comments) can be added in parallel
- T023-T025 (documentation) independent from T026 (commit message)

---

## Phase Completion Criteria

| Phase | Status | Tasks | Criteria |
|-------|--------|-------|----------|
| **Phase 1** | Ready | T001-T004 | Structures compile, functions work on isolated data |
| **Phase 2** | Ready | T005-T006 | Parsing complete, all --setenv options accumulated |
| **Phase 3** | Ready | T007-T009 | execve() used when --clearenv set, backward compatible |
| **Phase 4** | Ready | T010-T022 | 11+ tests passing, edge cases covered |
| **Phase 5** | Ready | T023-T030 | Documented, no regressions, memory safe |

---

## Success Verification

After completing all tasks:

```bash
# Test isolation
export SECRET=hidden
bwrap --clearenv /bin/sh -c 'echo $SECRET'
# Output: (empty) ✓

# Test explicit variables
bwrap --clearenv --setenv TEST=hello /bin/sh -c 'echo $TEST'
# Output: hello ✓

# Test backward compatibility
export MYVAR=value
bwrap /bin/sh -c 'echo $MYVAR'
# Output: value ✓

# Test suite
meson setup build && cd build && ninja test
# Output: all tests pass ✓
```

---

## Implementation Notes

- All changes to `bubblewrap.c` around options parsing (~1200-1800) and exec (~2200+)
- New test file: `tests/test-clearenv.sh`
- No changes to other source files (backward compatible)
- Use project's xcalloc/xmalloc (fatal on error)
- Use project's linked list patterns (DEFINE_LINKED_LIST)
- Follow existing code style and conventions

---

## Ready for Implementation

All tasks are defined, sequenced with dependencies, and ready for execution. Phases can begin immediately with Phase 1 foundation work.

**Estimated Total Time**: ~15 days (per plan.md)
- Phase 1: 1-2 days
- Phase 2: 1 day
- Phase 3: 1-2 days
- Phase 4: 2-3 days  
- Phase 5: 1 day

**Next Step**: Begin Phase 1 with T001 (SetEnv struct definition)
