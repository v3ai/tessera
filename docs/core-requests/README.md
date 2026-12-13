# Core requests

Modules never edit `modules/core`, `shell/`, `cmake/` or another module.
When you need something there, append to `docs/core-requests/<your-module>.md`
(create it on your branch; it is the only file outside your module you may
touch). The architect batches requests into core changes on `trunk`.

These files are a log. Requests written while Vera was packaged for postmarketOS name its
packages (APKBUILD, apk, tinydm, `packaging/pmos`); the same things now live in `packaging/deb/`
and `docs/OS-BASE.md` (Ubuntu, apt, `vera-session.service`).

Template:

```markdown
## <short title>
- Status: open
- Need: what you need (token, API, ShellState property, slot change, CMake DEPENDS, fix)
- Why: the user-visible behavior it enables
- Proposed API: exact names/types/signals
- Workaround meanwhile: what you did locally (so it can be removed later)
```

Examples of things that belong here: a new `Theme` token, a new ShellState
property or a second writer for an existing one, a gesture arbitration change,
a new device-profile field, a `DEPENDS` edge that is not in the module DAG
(AGENTS.md, "Module dependencies") or would create a cycle, a bug in an
EdgeSwipeArea/Material/SpringValue, a new mock app, a slot z-order change.

Not a core-request: editing your own `modules/<m>/CMakeLists.txt` (DEPENDS on
a lower layer of the DAG, LIBS, QT, SINGLETONS) - just do it on your branch.
