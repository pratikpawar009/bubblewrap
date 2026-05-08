# Feature Specification: Fix --clearenv Environment Leak

**Date**: 8 May 2026
**Status**: Active - Specification Phase
**Issue References**: #725, #1

---

## Problem Statement

The `--clearenv` flag is intended to isolate containers by preventing parent process environment variables from being visible. However, the current implementation has a critical security gap: when `--clearenv` is used without `--as-pid-1`, parent environment variables leak to child processes through `/proc/1/environ`.

### Current Behavior (Issue)

```bash
export SECRET=hidden
bwrap --clearenv /bin/sh -c 'echo $SECRET'
# Output: hidden  ✗ Should be empty!
```

Users relying on `--clearenv` to hide sensitive environment variables (API keys, credentials, database passwords) face a security risk where these variables become visible to child processes despite the flag's intent.

### Business Impact

- **Severity**: HIGH - Security vulnerability affecting all users relying on `--clearenv` for isolation
- **Scope**: Affects container isolation guarantees when `--clearenv` is used
- **Users Affected**: All developers and operators using bubblewrap for security-sensitive workloads

---

## Desired Outcome

With the fix applied, environment variables should be properly isolated:

```bash
export SECRET=hidden
bwrap --clearenv /bin/sh -c 'echo $SECRET'
# Output: (empty)  ✓ Correct!
```

---

## Functional Requirements

1. **FR1: Environment Isolation with --clearenv**
   - When `--clearenv` is specified, zero parent process environment variables should be visible to the child process
   - This applies regardless of whether `--as-pid-1` is used or not
   - Acceptance: No environment variables from parent visible when running `env` inside container

2. **FR2: Explicit Variable Support**
   - When `--clearenv` and `--setenv` are combined, only explicitly set variables should be visible
   - Each `--setenv KEY=VALUE` should be available in the child process
   - Acceptance: `bwrap --clearenv --setenv TEST=value /bin/sh -c 'echo $TEST'` outputs `value`

3. **FR3: Special Variable Handling**
   - Sensitive environment variables (LD_*, PATH, HOME, etc.) should be completely cleared with `--clearenv`
   - No special exceptions or leakage of system variables
   - Acceptance: LD_PRELOAD, LD_LIBRARY_PATH, and other LD_* variables are empty

4. **FR4: Backward Compatibility**
   - Default behavior when `--clearenv` is NOT specified remains 100% unchanged
   - No impact on existing flag combinations or workflows
   - Acceptance: All existing tests pass without modification

5. **FR5: Error Handling**
   - Proper error messages on memory allocation failure
   - Graceful handling of edge cases (very large environment, null values, etc.)
   - Acceptance: Process creates clear error messages for error conditions

---

## User Scenarios

### Scenario 1: Security-Sensitive Container with Temp Credentials
**Actor**: DevOps engineer running containers with temporary credentials  
**Goal**: Ensure container process cannot access parent process secrets  
**Steps**:
1. Set temporary AWS credentials in parent shell: `export AWS_ACCESS_KEY_ID=secret123`
2. Run isolated container: `bwrap --clearenv --setenv AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID /container/app`
3. Container application runs without access to other parent environment variables

**Expected Outcome**: Application receives only explicitly set AWS credential, not parent's other variables like HOME, USER, PATH, etc.

### Scenario 2: Isolated Development Environment
**Actor**: Developer building untrusted code in isolated container  
**Goal**: Prevent accidental exposure of development secrets (API keys, tokens)  
**Steps**:
1. Parent shell has various development environment variables
2. Developer runs: `bwrap --clearenv --proc /proc --unshare-pid /bin/bash`
3. Inside container, developer checks environment: `env | wc -l`

**Expected Outcome**: Container sees empty environment (0 variables or only requested ones), preventing accidental variable leakage

### Scenario 3: Multi-tier Application with Different Privilege Zones
**Actor**: System architect deploying multi-component application  
**Goal**: Ensure different components see different environment variables  
**Steps**:
1. Parent has APP_SECRET, DB_PASS, API_TOKEN in environment
2. Run component A: `bwrap --clearenv --setenv APP_SECRET=$APP_SECRET /component-a`
3. Run component B: `bwrap --clearenv --setenv DB_PASS=$DB_PASS /component-b`

**Expected Outcome**: Component A never sees DB_PASS; Component B never sees APP_SECRET

---

## Success Criteria

1. **SC1: Complete Isolation**
   - Zero parent environment variables visible with `--clearenv`
   - Measurable: Running `env` in isolated container shows only explicitly set variables

2. **SC2: Explicit Variables Visible**
   - All `--setenv` variables present and accessible in child process
   - Measurable: ≥99% of set variables successfully passed (accounting for invalid names)

3. **SC3: Backward Compatibility Maintained**
   - Default behavior (without `--clearenv`) unchanged
   - Measurable: 100% of existing tests pass without modification

4. **SC4: No Side Effects**
   - No impact on other bubblewrap flags or feature combinations
   - Measurable: All existing flag combinations work as before

5. **SC5: Comprehensive Test Coverage**
   - Test isolation with 50+ parent environment variables
   - Test explicit variables visibility
   - Test special variables handling (LD_*, PATH, HOME)
   - Test flag combinations with other bubblewrap features
   - Measurable: ≥10 new tests added to test suite

6. **SC6: Memory Safety**
   - No memory leaks or corruption
   - Proper error handling for edge cases
   - Measurable: No valgrind errors on isolated container execution

---

## Key Entities

**Environment Variables**: Named values in parent process environment that should be isolated
**Child Process**: The container/application launched by bubblewrap
**--clearenv Flag**: The CLI switch that enables environment isolation
**--setenv Option**: The CLI option that explicitly sets variables in child process
**execve()**: The syscall mechanism for process execution with custom environment

---

## Assumptions

1. **Security Model**: Assumes environment variables are a valid isolation boundary for this feature
2. **Execution Mechanism**: Uses standard POSIX `execve()` syscall (available on all supported Linux systems)
3. **Memory Semantics**: Assumes project's `xcalloc`/`xmalloc` fatal-on-error allocation is appropriate for environment building
4. **Data Structure**: Assumes linked list (DEFINE_LINKED_LIST macro) is suitable for accumulating --setenv options
5. **Scope**: This fix addresses environment variable leakage only; does not address other potential information leakage channels

---

## Out of Scope

- Changes to how `--as-pid-1` works or interacts with namespace handling
- Changes to security model beyond environment variable isolation
- Performance optimization of environment handling
- Changes to other bubblewrap flags or options
- Documentation updates beyond code comments (will be handled separately)

---

## Implementation Notes

- The fix requires modifying `bubblewrap.c` around the `execvp()` call
- When `--clearenv` is specified, use `execve()` instead of `execvp()` with a custom environment vector
- Accumulate `--setenv` options in a data structure for building the environment vector
- Preserve the existing code path for normal execution (when `--clearenv` not specified)

---

## Related Issues

- Issue #725: --clearenv leaks parent environment
- Issue #1: Referenced security concern about environment isolation

---

## Success Outcome

Users can confidently use `--clearenv` for environment isolation, knowing that parent process environment variables will not leak to child processes. This restores the security guarantee expected from the flag and protects users working with sensitive credentials and secrets.
