# eigooo

A lightweight personal app for Japanese-to-English writing and English proofreading on iPhone and macOS.

## Goals

- Paste a few sentences and get copy-ready English quickly
- Proofread English while preserving the writer's intent and tone
- Show the main result first, with Japanese explanations and alternatives folded away until needed
- Run entirely with a local LLM, with no server communication
- Start with a simple paste-and-run screen, then add shortcut integrations later

## Design

See [docs/DESIGN.md](docs/DESIGN.md).

## Status

Design phase. The first implementation will use Apple Foundation Models, with the inference layer kept replaceable so another local model runtime can be added if quality is insufficient.
