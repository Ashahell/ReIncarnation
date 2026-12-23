# RIAPP stack gate (2026-12-23)

AROS task stacks are fixed, and nothing checked that ours are large enough. `ri_audit.sh` now does,
after the RIAPP link, on the objects of that build (`-fcallgraph-info=su`, which does not change code).
The tool is `aros_stack.py` from the shared aros-architecture skill.

| Task | Needs, with 8 KB reserve | Has |
|---|---|---|
| main (from a Shell) | 28,936 | 40,960 |
| `live_task` (audio) | 26,648 | 32,768 |
| `bridge_task` (MIDI in) | 8,576 | 16,384 |
| `sender_task` (MIDI out) | 8,328 | 16,384 |

- The task sizes are read from the source. A new task with its own stack fails the gate until it is
  added to the list.
- `rbng_cprg_line` puts 53 KB on the stack. Only `tools/inspect.c` and a unit test call it, so it is
  left out; the gate fails if RIAPP starts calling it.
- Not seen: calls through pointers and into AROS libraries. The reserve is for those.
