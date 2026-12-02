---
type: llm
focus: {source: file, path: "Documentation/SystemDesign/Overview.md"}
weight: 3
---

The agreed placement is recorded in the system design as a cross-cutting concern.

Pass when ALL of these hold:
- The Overview has a Cross-cutting concerns section (a table of concern, mechanism, producer, consumers and fitness test, or close to it) with a row for job timing and logging.
- That row names the mechanism in one line (a wrapper, decorator or similar), and its producers or consumers cover all three jobs, not only ExportJob.
- The row has a fitness test that code can be checked against, for example "no job type calls Date() for timing or print for logging" or "logging only in the log listener".
- The row reads `settled` (or the section carries the agreement), and the decision appears in the Decisions table or is linked from it.
- Nothing in the doc goes into the mechanism's internals (no code, no field lists for the wrapper).

Fail if the section is missing, covers only ExportJob, or has no fitness test. Quote the line that decides a FAIL.
