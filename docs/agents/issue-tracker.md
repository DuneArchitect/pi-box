# Issue tracker: Linear

Issues and specs for this repo live in Linear: team **Spice Runners** (`SR`), project **pi-box** (`P-SR-3`). Use the Linear MCP server (`mcp__linear-server__*`) for all operations. Pass Markdown with literal newlines, not escape sequences.

## Conventions

- **Create an issue**: `save_issue` with `team: "SR"`, `project: "pi-box"`, `title`, `description`. Omit `id`.
- **Read an issue**: `get_issue` with the identifier (e.g. `SR-42`). Add `includeRelations: true` when blocking matters. Read the thread with `list_comments`.
- **List issues**: `list_issues` with `team: "SR"`, `project: "pi-box"`, filtered by `label`, `state`, or `parentId`.
- **Parent issue**: a spec or other multi-ticket effort is a parent issue carrying the `Epic` label.
- **Sub-issue**: `save_issue` with `parentId: "<parent identifier>"`. Sub-issues don't get the `Epic` label.
- **Blocking**: Linear's native relations. `save_issue` with `blockedBy` / `blocks` (append-only) and `removeBlockedBy` / `removeBlocks` to drop an edge. Don't use the `Blocked` label or `Blocked` status to express a dependency.
- **Comment**: `save_comment` with `issueId`.
- **Apply / remove labels**: `save_issue` with `addLabels` / `removeLabels`. Never pass `labels`, which replaces the whole set and would strip `Epic` or other labels.
- **Close**: comment first, then `save_issue` with `state: "Done"`. For `wontfix`, use `state: "Canceled"`. For duplicates, use `duplicateOf`.

## When publishing to issue tracker

Create a Linear issue in `SR` / `pi-box`. A spec becomes a parent issue labelled `Epic`, and its tickets become sub-issues of it.
