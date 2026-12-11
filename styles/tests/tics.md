# Fixture: every passage-level LLMTics rule fires

## Overview

Great question! The cache is the load-bearing piece here. It's worth noting that the old path still runs. Here's the thing: nobody reads it. That's a regression dressed as a performance win. This isn't about speed — it's about correctness.

The fix? Simple. Not a detail. A design decision. Ship it.

The hook runs — after each edit — on the changed file — and nowhere else.

Config flows from the flake → the module → the generated settings file.

The new layout represents a significant shift in how hosts are declared.

The activation script, which runs during every switch on every host in the fleet, reads the generated settings, merges them with the mutable file the harness writes, and then restarts each affected service before the next login.

- **Speed**: faster builds.
- **Safety**: fewer surprises.
- **Scope**: smaller diffs.
- **Cost**: lower bills.
