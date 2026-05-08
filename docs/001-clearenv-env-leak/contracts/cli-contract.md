# CLI Contract: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Type**: Command-Line Interface Contract  
**Audience**: CLI users, script authors, tool integrators  

---

## Overview

This document defines the command-line interface contract for the `--clearenv` environment isolation feature in bubblewrap.

---

## Flag Syntax

### --clearenv (boolean flag)

**Format**: `--clearenv`

**Purpose**: Enable environment variable isolation for the child process

**Behavior**:
- When specified: No parent process environment variables visible to child
- When omitted: Default behavior (environment inherited from parent)

**Placement**: Can appear anywhere in the command line before positional arguments

**Examples**:
```bash
bwrap --clearenv /bin/sh
bwrap --clearenv --proc /proc /bin/bash
bwrap --unshare-pid --clearenv /bin/sh
```

**Constraints**:
- No arguments following --clearenv
- Does not consume next positional argument
- Can be combined with any other flags

---

## Option Syntax

### --setenv KEY=VALUE (option with argument)

**Format**: `--setenv KEY=VALUE`

**Purpose**: Explicitly set an environment variable in the child process

**Behavior**:
- When --clearenv is used: Variable appears in child's environment
- When --clearenv is NOT used: Variable is added to child's inherited environment
- Multiple occurrences: All variables appear; duplicate keys = last value wins

**Placement**: Can appear multiple times, anywhere in command line before positional arguments

**Examples**:
```bash
# Single variable
bwrap --clearenv --setenv USER=nobody /bin/bash

# Multiple variables
bwrap --clearenv --setenv USER=nobody --setenv HOME=/tmp /bin/bash

# With other flags
bwrap --clearenv --setenv PATH=/bin --proc /proc /bin/sh

# Variable with empty value
bwrap --clearenv --setenv DEBUG= /bin/bash
```

**Variable Format**: `KEY=VALUE`
- `KEY`: Must match pattern `[A-Za-z_][A-Za-z0-9_]*` (valid POSIX environment variable name)
- `VALUE`: Any string (including empty string after `=`)

---

## Validation & Error Handling

### Parse-Time Validation

Errors detected during option parsing cause immediate failure with clear error message and usage help.

#### Invalid --setenv Format

**Error Condition**: `--setenv` argument does not contain exactly one `=` or has invalid key

**Examples**:
```bash
bwrap --clearenv --setenv NOEQUALS /bin/bash
# Error: invalid --setenv format: NOEQUALS (contains no '=')

bwrap --clearenv --setenv =NOKEY value /bin/bash
# Error: invalid --setenv format: =NOKEY (empty key)

bwrap --clearenv --setenv "123INVALID=value" /bin/bash
# Error: invalid --setenv format: key cannot start with digit

bwrap --clearenv --setenv "INVALID KEY=value" /bin/bash
# Error: invalid --setenv format: key contains invalid character ' '
```

**Error Output Format**:
```
bwrap: error: invalid --setenv format: <details>
usage: bwrap [OPTION]... PROGRAM [ARGS]...

Set or modify environment variables:
  --clearenv                 Clear environment (isolate child from parent)
  --setenv KEY=VALUE         Set environment variable
```

**Exit Code**: 1

### Runtime Validation

Errors from program execution (not found, permission denied, etc.) handled by execve() errors (existing behavior).

---

## Backward Compatibility

### Without --clearenv

When `--clearenv` is NOT specified:

```bash
bwrap /bin/bash
# Child gets parent's full environment (current behavior unchanged)
```

All existing command lines without `--clearenv` work identically to before the fix.

### With --setenv (existing feature usage)

Existing `--setenv` behavior unchanged:
- Without --clearenv: variable added to parent's environment
- With --clearenv: variable available in isolated environment

---

## Combined Flag Semantics

### --clearenv with other flags

`--clearenv` is orthogonal and combines naturally with other bubblewrap flags:

| Combination | Behavior |
|-------------|----------|
| `--clearenv --proc ProcDir` | Child has isolated env AND isolated /proc |
| `--clearenv --unshare-pid` | Child has isolated env AND isolated PID namespace |
| `--clearenv --ro-bind SRC DST` | Child has isolated env AND mounted filesystem |
| `--clearenv --dev device` | Child has isolated env AND device access |
| `--clearenv --as-pid-1` | Child is PID 1 with isolated env (strongest isolation) |
| `--clearenv --setenv VAR=val` | Child sees only explicitly set variables |

### --setenv with --clearenv (primary interaction)

```bash
# Only explicitly set variables visible
bwrap --clearenv --setenv A=1 --setenv B=2 /bin/sh -c 'echo $A $B'
# Output: 1 2

# Parent vars not visible
export SECRET=hidden
bwrap --clearenv --setenv A=1 /bin/sh -c 'echo $SECRET'
# Output: (empty)
```

### Multiple --setenv with duplicate keys

```bash
# Last value wins (standard override semantics)
bwrap --clearenv --setenv USER=alice --setenv USER=bob /bin/sh -c 'echo $USER'
# Output: bob
```

---

## Environment Variable Isolation Guarantees

### When --clearenv is used

The child process environment contains:
- ✅ All variables passed via --setenv KEY=VALUE
- ✅ Empty environment if no --setenv options
- ❌ No variables from parent process environment
- ❌ No system defaults (PATH, HOME, USER, etc.)
- ❌ No LD_* variables for library loading
- ❌ No shell-specific variables (SHELL, etc.)

### Testable Property

```bash
# Test: No parent env visible
export PARENT_VAR=secret
bwrap --clearenv /bin/sh -c 'env | grep PARENT_VAR'
# Output: (empty, no match)

# Test: Only setenv visible
bwrap --clearenv --setenv TEST=value /bin/sh -c 'env | grep TEST'
# Output: TEST=value
```

---

## Exit Codes

| Code | Condition |
|------|-----------|
| 0 | Child process exited with 0 (success) |
| 1+ | Child process exited with that code (exit status) |
| 1 | Parse error in --setenv format (invalid key/value) |
| Error from execve() | Program not found, permission denied, etc. |

---

## Usage Examples

### Example 1: Completely Isolated Shell

```bash
bwrap --clearenv /bin/bash
# Bash runs with empty environment
# Must use --setenv to set any variables
```

### Example 2: Minimal Environment Setup

```bash
bwrap --clearenv \
  --setenv PATH=/bin:/usr/bin \
  --setenv HOME=/tmp \
  --setenv TERM=xterm \
  /bin/bash
```

### Example 3: Secure Application Container

```bash
export APP_API_KEY=sk-1234567890
bwrap --clearenv \
  --setenv APP_API_KEY=$APP_API_KEY \
  --setenv APP_ENV=production \
  --proc /proc \
  --unshare-pid \
  /app/bin/myapp
# Child process can only see APP_API_KEY and APP_ENV
```

### Example 4: With Other Sandbox Features

```bash
bwrap --clearenv \
  --setenv HOME=/tmp \
  --setup-bind / / \
  --tmpfs /tmp \
  --ro-bind /usr /usr \
  --unshare-user \
  --unshare-net \
  --uid 1000 \
  /bin/bash
```

---

## Specification Version

- **Version**: 1.0
- **Date**: 2026-05-08
- **Stability**: Stable (locked for implementation phase)

This CLI contract defines the user-facing guarantees of the feature independent of implementation details. Implementation must not add side effects or change this contract.

---

## Appendix: Grammar Definition

```ebnf
clearenv_feature = ( "--clearenv" | ("--setenv" "=" IDENTIFIER) )*

IDENTIFIER = [A-Za-z_] [A-Za-z0-9_]*

KEY_VALUE = IDENTIFIER "=" VALUE

VALUE = <any string except whitespace if unquoted, or quoted string>
```

---

Ready for quickstart guide.
