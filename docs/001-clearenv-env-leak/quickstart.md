# Quickstart Guide: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Audience**: End users, developers using bubblewrap  

---

## Overview

The `--clearenv` flag enables **environment variable isolation**: child processes cannot access parent process environment variables. This guide shows practical examples of using the feature.

---

## Basic Concepts

### Problem: Environment Leakage

By default, child processes inherit parent environment variables:

```bash
# Parent process
export SECRET_TOKEN=my-secret-key
export DEBUG=true
export USER=alice

# Child sees everything
bwrap /bin/bash
(inside container)
$ env
SECRET_TOKEN=my-secret-key
DEBUG=true
USER=alice
...
```

### Solution: --clearenv

The `--clearenv` flag isolates the child's environment:

```bash
# Parent process has secret variables
export SECRET_TOKEN=my-secret-key
export DEBUG=true

# Child environment is isolated
bwrap --clearenv /bin/bash
(inside container)
$ env
(empty or minimal)
```

---

## Common Usage Patterns

### Pattern 1: Empty Isolated Environment

```bash
bwrap --clearenv /bin/bash
```

**Result**: 
- Child shell has empty environment
- Variables must be set explicitly inside shell
- Strongest isolation

**Use Case**: Testing applications that shouldn't rely on inherited variables

---

### Pattern 2: Minimal Environment Setup

```bash
bwrap --clearenv \
  --setenv PATH=/bin:/usr/bin \
  --setenv HOME=/tmp \
  --setenv TERM=xterm \
  /bin/bash
```

**Result**:
- Child sees only: PATH, HOME, TERM
- Parent's other variables hidden
- Useful for reproducible environments

**Use Case**: Running scripts that need basic paths but no secrets

---

### Pattern 3: Secure Container with Secrets

```bash
# Set secret in parent
export DATABASE_PASSWORD="db-pass-123"
export API_KEY="sk-abc-def-ghi"
export APP_ENV="production"

# Pass only required secrets to container
bwrap --clearenv \
  --setenv DATABASE_PASSWORD="$DATABASE_PASSWORD" \
  --setenv API_KEY="$API_KEY" \
  --setenv APP_ENV="$APP_ENV" \
  /app/bin/server
```

**Result**:
- Container sees only: DATABASE_PASSWORD, API_KEY, APP_ENV
- Container cannot access parent's USER, HOME, shell history, etc.
- Explicit secrets passed, nothing leaked

**Use Case**: Production deployments where secrets must be isolated

---

### Pattern 4: Protecting Shell History and Config

```bash
# Your shell has .bashrc with aliases, functions, history
bwrap --clearenv --proc /proc --unshare-pid /bin/bash
```

**Result**:
- Child bash starts empty
- Cannot access shell history from parent
- Cannot see parent processes
- Cannot access parent's config files

**Use Case**: Running untrusted scripts safely

---

### Pattern 5: Multi-Container Application

```bash
# Front-end component (only needs basic env)
bwrap --clearenv \
  --setenv PORT=3000 \
  --setenv NODE_ENV=production \
  /app/frontend/bin/server &

# API component (needs different secrets)
bwrap --clearenv \
  --setenv PORT=3001 \
  --setenv NODE_ENV=production \
  --setenv DATABASE_URL="$DB_URL" \
  --setenv JWT_SECRET="$JWT_SECRET" \
  /app/api/bin/server &

# Worker component (needs different subset)
bwrap --clearenv \
  --setenv QUEUE_URL="$QUEUE_URL" \
  --setenv WORKER_THREADS=4 \
  /app/worker/bin/process &
```

**Result**:
- Each component sees only its required secrets
- Front-end doesn't see DATABASE_URL
- API doesn't see QUEUE_URL
- Worker doesn't see PORT
- Each has its own isolated environment

**Use Case**: Microservices where different components have different privileges

---

## Troubleshooting

### Problem: "Command not found"

```bash
bwrap --clearenv /usr/local/bin/myapp
# Error: Command not found
```

**Reason**: When environment is cleared, PATH is not set, so bubblewrap can't search for program.

**Solution**: Use absolute path or set PATH:

```bash
# Option 1: Use absolute path
bwrap --clearenv /usr/local/bin/myapp

# Option 2: Set PATH to find program
bwrap --clearenv \
  --setenv PATH=/usr/local/bin:/usr/bin:/bin \
  myapp
```

---

### Problem: "Program exited unexpectedly"

```bash
bwrap --clearenv /bin/bash
bash: line 1: export: command not found
bash: no such file or directory
```

**Reason**: Bash is starting but can't find standard utilities (HOME not set, shells paths missing, etc.).

**Solution**: Set up basic environment:

```bash
bwrap --clearenv \
  --setenv HOME=/tmp \
  --setenv PATH=/bin:/usr/bin \
  --setenv SHELL=/bin/bash \
  --setenv TERM=xterm \
  /bin/bash
```

---

### Problem: "Variable not visible after setting"

```bash
export MY_VAR=hello
bwrap --clearenv /bin/bash
$ echo $MY_VAR
(shows nothing - only shows if set with --setenv)
```

**Reason**: Parent environment variables don't propagate with `--clearenv`.

**Solution**: Use `--setenv` to explicitly pass variables:

```bash
export MY_VAR=hello
bwrap --clearenv --setenv MY_VAR="$MY_VAR" /bin/bash
# Now inside container:
$ echo $MY_VAR
hello
```

---

## Verification

### Verify Isolation Works

```bash
# Set secret in parent
export SECRET=my-secret

# Run container and check isolated environment
bwrap --clearenv /bin/bash -c 'echo "Secret visible: $SECRET"'
# Output: Secret visible: 
# (empty - isolation working!)
```

### Verify Variables Are Available

```bash
# Pass variables with --setenv
bwrap --clearenv --setenv A=1 --setenv B=2 /bin/bash -c 'echo "A=$A B=$B"'
# Output: A=1 B=2
```

### List Environment Variables

```bash
# See what the container sees
bwrap --clearenv --setenv X=1 /bin/bash -c 'env | sort'
# Output:
# X=1
```

---

## Best Practices

### ✅ DO

- **Use --clearenv for security-sensitive applications** where secrets must not leak
- **Explicitly set variables** you need via `--setenv`
- **Test your application** in isolated environment before production
- **Use absolute paths** for programs or set PATH via `--setenv`
- **Audit what variables you're passing** to containers

### ❌ DON'T

- **Don't rely on parent environment** when using `--clearenv`
- **Don't pass sensitive variables** through parent shell history; use environment files or secure vaults instead
- **Don't assume typical environment** (PATH, HOME, USER, etc.) will exist
- **Don't forget --setenv PATH** if you need to run programs by name (not absolute path)
- **Don't confuse with --as-pid-1**: `--clearenv` isolates environment; `--as-pid-1` isolates PID namespace

---

## Integration with Other Features

### Combining with --proc (process isolation)

```bash
bwrap --clearenv \
  --setenv HOME=/tmp \
  --proc /proc \
  /bin/bash
```

Result: Both environment AND process tree isolated

### Combining with --unshare-pid (PID namespace)

```bash
bwrap --clearenv \
  --setenv HOME=/tmp \
  --unshare-pid \
  /bin/bash
```

Result: Child can't see parent processes

### Combining with filesystem isolation

```bash
bwrap --clearenv \
  --setenv HOME=/tmp \
  --ro-bind / / \
  --tmpfs /tmp \
  /bin/bash
```

Result: Environment isolated AND filesystem read-only

---

## Examples by Use Case

### Use Case: Development & Testing

```bash
# Run test suite in isolated environment
bwrap --clearenv \
  --setenv TEST_ENV=test \
  --setenv PYTHONPATH=/app \
  /usr/bin/python -m pytest tests/
```

Benefits:
- Tests can't accidentally use parent's secrets
- Reproducible environment
- Tests fail fast if dependencies missing

---

### Use Case: Untrusted Scripts

```bash
# Run sketchy script safely
bwrap --clearenv \
  --setenv PATH=/bin:/usr/bin \
  --proc /proc \
  --unshare-pid \
  /bin/bash ./untrusted.sh
```

Benefits:
- Script can't access parent's history/config
- Script can't see parent's processes
- Environment tightly controlled

---

### Use Case: CI/CD Pipeline Job

```bash
#!/bin/bash
# Run job in isolated container

bwrap --clearenv \
  --setenv CI=true \
  --setenv CI_COMMIT=$CI_COMMIT \
  --setenv CI_JOB_TOKEN=$CI_JOB_TOKEN \
  --setenv BUILD_DIR=/tmp/build \
  --tmpfs /tmp/build \
  --proc /proc \
  /usr/bin/bash -c '
    set -e
    git clone --depth 1 https://...
    cd repo
    ./build.sh
  '
```

Benefits:
- Each job gets isolated environment
- Secrets explicitly controlled
- Previous job's state doesn't leak
- Reproducible builds

---

### Use Case: Multi-User System

```bash
# User alice runs her application
bwrap --clearenv \
  --setenv USER=alice \
  --setenv HOME=/home/alice \
  --uid 1000 \
  /app/start.sh

# User bob runs his application (won't see alice's env)
bwrap --clearenv \
  --setenv USER=bob \
  --setenv HOME=/home/bob \
  --uid 1001 \
  /app/start.sh
```

Benefits:
- Applications can't interfere via environment
- Credentials isolated per user
- Multi-tenancy safer

---

## What's NOT Isolated by --clearenv

The `--clearenv` flag isolates **environment variables only**. Other channels remain available:

- **Filesystems**: Use `--ro-bind`, `--tmpfs` to isolate
- **Processes**: Use `--proc`, `--unshare-pid` to isolate
- **User ID**: Use `--uid` to change user
- **Networking**: Use `--unshare-net` to isolate
- **Capabilities**: Use `--drop-caps` to restrict

For complete isolation, combine `--clearenv` with other appropriate flags.

---

## Summary

| Concept | What It Does |
|---------|-------------|
| **--clearenv** | Isolates environment variables from parent |
| **--setenv KEY=VAL** | Explicitly set variable in child |
| **Multiple --setenv** | All explicit variables visible to child |
| **No --setenv** | Child has completely empty environment |
| **Last --setenv wins** | Duplicate keys: later value overrides |

**Key Takeaway**: Use `--clearenv --setenv VAR=value` to give containers exactly the secrets they need and nothing more.

---

Ready for implementation planning.
