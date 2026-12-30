---
name: sdlc-software-design
description: Decide on duplication, SOLID boundaries, patterns, coupling and refactoring while writing or reviewing code, with concrete rules instead of definitions.
---

# SDLC Software Design

Use this skill when a task adds a module, changes a boundary or removes duplication, and when you review a design. Follow the existing architecture first; these rules decide what it leaves open.

## 1. Before You Add Structure

- **Existing architecture:** Find how the project solves the same kind of problem, and do it that way. If that way is wrong, propose the change in the spec or an ADR; do not start a second style inside a task.
- **Patterns:** Use one only for a problem that exists now, and name that problem in one sentence. "We may need it later" is a reason to wait.
- **Abstractions:** One implementation needs no interface, unless it crosses a real boundary. Remove a layer that only forwards calls.

## 2. Duplication

- Join code only when it is the same business rule: a change in one copy would always need the same change in the other.
- Code that only looks alike stays apart. A shared helper that needs flags to serve its callers joined two rules; split it.
- A rule with two owners, such as a limit checked in the client and the server, needs one source or a test that compares both.

## 3. SOLID at Real Boundaries

A real boundary is where code meets something that changes on its own: a network, a database, a vendor, a clock, another team's module.

- **Single responsibility:** Split a unit when two different reasons to change meet in it, not when it reaches a number of lines.
- **Open/closed:** Add an extension point when the second real variant arrives.
- **Substitution:** Every implementation keeps the promises of the contract, errors included. A caller that checks the type shows that one does not.
- **Interface segregation and inversion:** The caller defines the small interface that it needs, and the adapter depends on it.

## 4. Coupling

- Pass the values that a function needs, not the object that contains them.
- Keep decisions apart from input and output, so that tests need no mocks for the rules.
- Avoid hidden links: shared mutable state, a required call order, or knowledge of another module's storage.
- Dependencies point toward the business rules, without cycles.

## 5. Refactoring

- Work in small green steps: tests pass before and after each one. Without tests, write characterization tests first.
- Do not mix a refactoring and a change of behavior in one commit.
- Stop when the task is done. Report other problems instead of fixing them.

## 6. Reviews

- A design finding is `Blocking` only when it shows concrete harm: a wrong result, a rule that can diverge, or a planned change that it prevents. Taste is `NonBlocking` or nothing.
- Language idioms belong to the project's packs. Checks that a tool can measure, such as complexity or import cycles, belong to linters.
