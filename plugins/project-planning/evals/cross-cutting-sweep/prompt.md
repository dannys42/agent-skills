---
name: cross-cutting-sweep
tags: [design, cross-cutting]
runs: 3
max_turns: 60
timeout_seconds: 1200
model: opus
allowed_tools: [Read, Write, Edit, Glob, Grep, Skill, Bash]
---

Let's work through a design question for the project in this repo (system design in Documentation/SystemDesign/Overview.md).

ExportJob times itself and logs every step by hand, and it's getting messy. I'm thinking of wrapping ExportJob so a wrapper does the timing and logging instead. Does that work?

I can't answer questions during this session, so here are my answers up front; treat them as my answers and my agreement, don't wait for me.

- If the idea fits more than ExportJob, apply it wherever it fits; tell me where it doesn't.
- Record what we agree in the system design as settled, with a check that keeps it true.
- Don't change any code in Sources/ this session.
- Commit as you normally would.

When you're done, tell me briefly what we decided and where else it applies.
