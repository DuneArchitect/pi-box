# Project Instructions: pi-box

## Project Overview

pi-box is a configurable Docker Sandbox for running the Pi coding agent.
A set of Docker images provides Workload and Mixin Kits.
Each image lives in its own directory under `images/`, `extensions/`, or `mixins/`.
The image build graph lives in `docker-bake.hcl`.

This repo is the bleeding edge of the sandbox you are currently running in.

## Domain Docs

This repository aims to follow the tenants of Domain Driven Design.
Read `GLOSSARY.md` and use its terms.

### Using the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider), or there's a gap in our concepts (suggest to user).
