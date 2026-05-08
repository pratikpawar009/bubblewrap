# Data Model: Fix --clearenv Environment Leak

**Date**: 8 May 2026  
**Status**: Design Phase  

---

## Entities & Relationships

### Entity 1: SetEnv Entry

**Purpose**: Represent a single --setenv KEY=VALUE option

**Structure**:
```
SetEnvEntry
├── key: string (variable name)
├── value: string (variable value)
└── linked_list_node: link to next/prev entry
```

**Constraints**:
- `key` must not be empty
- `key` must contain only valid environment variable name characters (alphanumeric + underscore)
- `key` must not start with digit (per POSIX standard)
- `value` can be empty string (creates variable with no value)
- Duplicate keys: last --setenv wins

**Lifecycle**:
1. Created: During option parsing when --setenv encountered
2. Stored: In linked list for accumulation
3. Used: Before execve() to build environment vector
4. Destroyed: Process replacement (exec) invalidates memory, OS cleanup

**Validation Rules**:
- Format: "KEY=VALUE" with exactly one '='
- Reject: "=VALUE" (missing key)
- Reject: "KEY" (missing value marker)
- Reject: "KEY SPACE=VALUE" (key contains invalid chars)

---

### Entity 2: Environment Vector

**Purpose**: Array of "KEY=VALUE" strings passed to execve()

**Structure**:
```
EnvironmentVector = [
  "KEY1=value1",
  "KEY2=value2",
  ...,
  "KEYN=valueN",
  NULL  // terminator
]
```

**Construction**:
- Size: N+1 pointers (N setenv entries + NULL terminator)
- Content: Built from SetEnvEntry list
- Memory: Allocated via xcalloc (fatal on failure)
- Lifetime: Passed to execve() (process image replaces, OS manages)

**Constraints**:
- Must be NULL-terminated (per execve() contract)
- Each string must be valid POSIX environment format
- No duplicates in vector (enforced during construction from linked list)

---

### Entity 3: Execution Path Selector

**Purpose**: Determine which execution mechanism to use

**State Machine**:
```
Input: --clearenv flag, program path

IF --clearenv is set:
  IF program path is absolute (/...):
    → Use execve() with resolved program path
  ELSE:
    → Search PATH in parent environment
    → Resolve absolute path
    → Use execve() with resolved path
    → If not found: error
ELSE:
  → Use execvp() (existing behavior)
```

**Decisions Required**:
1. Is --clearenv flag present? (boolean)
2. Does program path contain '/'? (boolean)
3. Is program found in parent PATH? (string → resolved path)

---

## State Transitions

### Option Parsing Phase

```
START: empty SetEnvEntry list

FOR EACH argument:
  IF argument is "--setenv":
    → Parse KEY=VALUE from next argument
    → Validate format
    → Create SetEnvEntry
    → Add to list
    → Count++
  IF argument is "--clearenv":
    → Set flag clearenv=true

END: list of N validated SetEnvEntry items, clearenv flag set
```

### Execution Phase

```
Input: setenv_list (linked list), clearenv flag, program, argv

IF clearenv flag is NOT set:
  → execvp(program, argv)  [existing path]
  → RETURN

// --clearenv is set:
IF program contains '/':
  → resolved_program = program  [already absolute]
ELSE:
  → resolved_program = search_path_in_parent(program)
  → IF not found: error("program not found")

// Build environment vector:
envp = xcalloc(count+1, sizeof(char*))
FOR EACH entry in setenv_list:
  → envp[i] = entry.key + "=" + entry.value
envp[count] = NULL

// Execute:
execve(resolved_program, argv, envp)
→ Never returns (process replaced)
```

---

## Data Structures (C Implementation)

### Linked List Entry

```c
struct setenv_entry {
  char *key;
  char *value;
  // Linked list pointers (via DEFINE_LINKED_LIST macro)
};

DEFINE_LINKED_LIST(struct setenv_entry);
```

### Usage During Parsing

```c
struct setenv_entry *setenv_list = NULL;
gint num_setenv = 0;

// During option parsing:
if (strcmp(argv[i], "--setenv") == 0) {
  char *entry = argv[++i];
  char *key = parse_key(entry);           // Validate & extract
  char *value = parse_value(entry);       // Validate & extract
  
  setenv_entry *new = xcalloc(1, sizeof(*new));
  new->key = xstrdup(key);
  new->value = xstrdup(value);
  linked_list_prepend(&setenv_list, new);
  num_setenv++;
}
```

### Environment Vector Construction

```c
char **build_environment_vector(struct setenv_entry *list, gint count) {
  char **envp = xcalloc(count + 1, sizeof(char*));
  gint i = 0;
  
  // Iterate linked list
  for (struct setenv_entry *entry = list; entry != NULL; entry = entry->link) {
    gint len = strlen(entry->key) + 1 + strlen(entry->value) + 1;
    char *env_string = xcalloc(len, sizeof(char));
    snprintf(env_string, len, "%s=%s", entry->key, entry->value);
    envp[i++] = env_string;
  }
  
  envp[count] = NULL;
  return envp;
}
```

---

## Validation Rules

### SetEnv Format Validation

**Rule**: All --setenv entries must be validated before exec

**Enforcement Points**:
1. During parsing: `validate_setenv_format(string)` → bool
2. On error: Call `usage()` and exit early
3. No partial state: Either all --setenv valid or process exits

**Validation Function**:
```c
gboolean validate_setenv_format(const char *entry) {
  char *equals = strchr(entry, '=');
  
  if (equals == NULL)
    return FALSE;  // No '=' found
  if (equals == entry)
    return FALSE;  // Empty key (=VALUE)
  
  // Check key characters (alphanumeric + underscore, don't start with digit)
  for (const char *c = entry; c < equals; c++) {
    if (!isalnum(*c) && *c != '_')
      return FALSE;
    if (c == entry && isdigit(*c))
      return FALSE;
  }
  
  // Value can be anything (including empty after '=')
  return TRUE;
}
```

**Error Message**:
```
"Invalid --setenv format: KEY must contain only alphanumerics and underscore, 
and KEY=VALUE format required. Got: {entry}"
```

---

## Backward Compatibility Guarantees

### Unchanged Behavior

**When --clearenv NOT specified**:
- Execution mechanism: unchanged (execvp)
- Environment: unchanged (inherited from parent)
- All flags: work as before
- No new failures: option parsing unchanged for other flags

**When --clearenv IS specified** (new feature):
- No interaction with existing flags
- Only changes environment, not other isolation mechanisms
- Composable with all other flags

---

## Integration Points

| System | Integration | Impact |
|--------|------------|--------|
| Option Parser | Parse --clearenv, --setenv | Adds new option handlers |
| Execution Phase | Conditional execvp vs execve | Changes exec mechanism |
| Memory Management | xcalloc for environment | Uses existing fatal-on-error |
| Error Handling | Validation errors during parsing | Exit with usage() |
| Testing | New test cases | No impact on existing tests |

---

## Edge Cases Handled

1. **Empty environment**: --clearenv without --setenv → envp[0] = NULL (valid)
2. **Duplicate keys**: Last --setenv KEY=VAL wins (override behavior)
3. **Empty values**: --setenv K= → valid (creates K with empty string)
4. **Very long keys/values**: Handled by xcalloc+snprintf (fatal if too large)
5. **Non-absolute program path**: Resolved via PATH search in parent
6. **Program not found**: execve() returns ENOENT, caught by existing error handling
7. **Invalid variable names**: Detected during parsing, usage() called

---

Ready for CLI Contract phase.
