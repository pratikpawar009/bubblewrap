# Bubblewrap Project Constitution

**Version**: 1.0.0  
**Ratification Date**: 2026-05-08  
**Last Amended Date**: 2026-05-08

## Project Mission

Bubblewrap provides a lightweight, user-friendly container runtime that enables unprivileged users to create isolated sandbox environments using Linux kernel features. The tool prioritizes clarity about its security boundaries and refuses to provide false guarantees.

## Core Principles

### Principle 1: Clear Threat Model Definition

We maintain explicit documentation about what bubblewrap protects against and what it does not. Security properties are defined precisely:

- **MUST** clearly distinguish between system security (privilege escalation protection) and sandbox security (process isolation).
- **MUST** articulate that bubblewrap is a toolkit for constructing sandboxes, not a complete ready-made security solution.
- **MUST** document that users (or frameworks using bubblewrap) are responsible for defining their own security model and selecting appropriate command-line arguments.
- **MUST** refuse unsafe configurations (e.g., refuse to operate if the binary is made setuid).

**Rationale**: Users and integrators need to make informed security decisions. Precise threat model communication prevents misuse.

### Principle 2: Unprivileged User Access

We prioritize enabling any user to access container features safely without requiring elevated privileges or system configuration.

- **MUST** implement using Linux user namespaces as the primary isolation mechanism.
- **MUST** not require setuid binary installation or special system permissions for normal operation.
- **MUST** ensure that tool usage does not enable privilege escalation attacks.
- **SHOULD** support a wide range of Linux distributions and kernel versions where practical.

**Rationale**: Container technology should be democratized and accessible to all users for development, testing, and personal use.

### Principle 3: Composability and Simplicity

We maintain a focused, composable tool that integrates well with other systems and avoids unnecessary complexity.

- **MUST** keep the core tool focused on sandbox construction, not attempting to provide complete ready-made sandboxes.
- **MUST** allow external frameworks (Flatpak, libgnome-desktop, etc.) to define their own security policies on top of bubblewrap.
- **SHOULD** maintain minimal dependencies and a lean codebase for easy review, maintenance, and extension.
- **SHOULD** provide clear, well-documented command-line interfaces and APIs.

**Rationale**: A simple, focused tool can be more thoroughly reviewed, understood, and correctly integrated into larger systems.

### Principle 4: Security as a Core Concern

Security is not a feature but a foundational aspect of everything we do.

- **MUST** treat all security reports seriously and responsibly; follow the Containers Projects Security Policy.
- **MUST** conduct design review for any feature that touches privilege escalation, process isolation, or filesystem boundaries.
- **MUST** maintain compatibility with standard Linux security mechanisms (e.g., `PR_SET_NO_NEW_PRIVS`, seccomp).
- **SHOULD** use proven, well-understood kernel features rather than creating novel security mechanisms.

**Rationale**: Container sandboxing is a security-sensitive domain where mistakes have serious consequences. Reliance on proven mechanisms reduces risk.

## Governance

### Amendment Procedure

Changes to this constitution require assessment of impact on dependent templates and artifacts:

1. Identify affected sections (principles, governance, rationale).
2. Determine semantic versioning bump type (MAJOR/MINOR/PATCH).
3. Update the constitution with new version and amendment date.
4. Propagate changes to dependent files:
   - `.state/templates/spec-template.md` (if scope/requirements change)
   - `.state/templates/plan-template.md` (if design guidelines change)
   - `.state/templates/tasks-template.md` (if task categories change)
   - Agent guidance files in `.github/agents/` (if workflows change)
5. Document changes in a Sync Impact Report.

### Versioning Policy

- **MAJOR**: Backward-incompatible changes to principles or governance (removal, redefinition).
- **MINOR**: New principles or substantially expanded guidance.
- **PATCH**: Clarifications, wording improvements, non-semantic refinements.

### Compliance Review

Constitution alignment is reviewed:
- When updating dependent templates.
- Annually or when significant project direction shifts occur.
- Upon major release cycles.

## Related Documents

- [Security and Disclosure Policy](SECURITY.md) — Threat models and vulnerability reporting.
- [Community Code of Conduct](CODE-OF-CONDUCT.md) — Community standards.
- [README](README.md) — Technical overview and use-cases.
