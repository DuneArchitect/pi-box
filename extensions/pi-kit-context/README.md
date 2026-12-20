# pi-kit-context

A Pi extension bundled with pi-box that loads agent instructions, "Kit context", into Pi's system prompt from every Workload and Mixin kit that configures it. Kit context is placed ahead of the user's `APPEND_SYSTEM.md`.

## Where Kit context comes from

When a sandbox is created, each kit writes a Markdown file into the Kit context directory, `/home/agent/.local/share/pi-kit-context`, via its lifecycle hook:

1. `workload/*.md`, from the Workload Kit
2. `mixins/*.md`, from Mixin Kits

Then Pi concatenates the contents when it starts. Workload Kit context loads first, followed by Mixin kits, sorted by file name within each directory. They are joined with a blank line and no added headers or dividers, so each file supplies its own. Empty files are skipped.

There is no terminator between the Kit context section and the user's `APPEND_SYSTEM.md`, so it is recommended to always have a header for any appended system prompt text.

## Overriding Kit context

To change or disable what a kit contributes, create a Kit context override with the same file name:

```sh
<pi-agent-directory>/pi-kit-context/<kit-name>.md
eg. "~/.pi/agent/pi-kit-context/pi-docker.md"
    "~/.pi/agent/pi-kit-context/github-mixin.md"
```

- A file with content replaces the kit's Kit context.
- An empty file turns it off.
- An override matching no kit file is ignored.

The Pi agent directory is `~/.pi/agent` by default, or set by `PI_CODING_AGENT_DIR`.
Kit context and overrides are read at session start, run `/reload` to apply edits.

## Errors

The extension never stops Pi from starting. A missing file or directory is skipped silently. Other read errors show a warning:

- An unreadable override falls back to the kit's Kit context.
- An unreadable kit file or directory is skipped.

## Configuration

| Variable | Purpose | Default |
| --- | --- | --- |
| `PI_KIT_CONTEXT_DIR` | Kit context directory, mainly for tests | `/home/agent/.local/share/pi-kit-context` |

## Development

The extension runs through jiti, it uses only Node built-ins and Pi's provided types.

Run the unit tests from the repo root (Node.js 22.18 or later):

```sh
node --test tests/pi-kit-context/index.test.ts
```
