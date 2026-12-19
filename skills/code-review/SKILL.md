---
name: code-review
description: >-
  Review code changes and pull requests. Use whenever asked to review a change,
  diff, branch, or PR.
---

# Code Review

Run these checks against the change under review before approving it. Never make
additional changes when reviewing, unless specifically requested.

## 1. Audit the change with the SDD `audit` skill

Determine which paths the change touches, then run the SDD plugin's `audit`
skill over them:

```bash
git diff --name-only origin/main...HEAD
```

Invoke the `audit` skill scoped to the changed paths and the subsystem they
belong to. It reports drift between the code and its ADRs and specs.

- Drift _introduced_ by the change means request changes: cite the violated
  ADR or spec requirement on the offending line.
- Pre-existing drift the change does not worsen is a note, not a blocker.

## 2. Confirm configuration is reversible

A NixOS configuration change is only safe while the machine can boot the
previous generation. Check the change does not break rollback, e.g.:

- no forward-only state migration a previous generation cannot read (database
  schema bumps, rewritten data directories, one-shot state migrations run at
  activation),
- nothing removes generations or garbage-collects the system profile,
- new secrets are not required to boot, so the previous generation still starts
  unattended.

If the change mutates state beyond what booting a previous generation can
undo, require an explicit rollback procedure in the change description.

## 3. Require verification on a test system for behavior changes

Any change that alters behavior must be verified on a test system before
approval — static checks, formatting, or a successful build alone are not
enough.

- Confirm the PR description or comments include evidence that the new or
  changed behavior was exercised on a test system (e.g., test host, VM, or
  staging environment) and observed working as expected.
- If a behavior change lacks test-system verification, request changes asking
  the author to verify it on a test system and report the results.
- Purely non-behavioral changes (documentation, comments, formatting) do not
  require this check.
- Any changes involving UI (redesign or adding or removing features) require
  screenshots or a screencast (optional).

## 4. Avoid hardcoding infrastructure pointers

Within NixOS configuration files, options from other services are reachable
through `config` parameter. If service A needs access to service B through a
URL or a port, the URL or port should not be hardcoded but rather use
corresponding option from service B configuration. This applies to usernames,
URLs, ports, system paths.

## 5. Disallow duplicating defaults in several places

Configuration to an application can usually be supplied via environment
variables, config files or command line arguments. Each of them are independent
and can provide layers of configurations, in addition to defaults potentially
hardcoded in the application itself.

On top of that, nix configuration options may also specify default values. This
is unacceptable. For any native (i.e. developed within repo) application,
defaults must not be specified more than once. If defaults exist in application,
nix options must not have defaults. If defaults exist in nix, application must
require all those flags.

If there are several environments in which application can be running (such as
production, manual test, automated test, ci), the common option values must be
extracted into defaults or a shared configuration object.
