# Agent Instructions

## Issue tracker

Issues live in Linear (team `SR`, project `pi-box`), accessed through the Linear MCP server. See `docs/agents/issue-tracker.md` when creating or updating issues. Only fetch or create issues when asked by user.

## Domain Docs

This repository aims to follow the tenants of Domain Driven Design.
Read `GLOSSARY.md`.

### Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

# Project Overview
A set of Docker images to provide Docker Sandbox workload and mixin kits.

The image build graph lives in `docker-bake.hcl`.
The image build graph (Upstream image → Base images → Workload Kits), build order, platforms, and tags are defined in `docker-bake.hcl` at the repo root. Future CI tooling is limited to triggering the build, providing secrets, and running `bin/release --release`.
