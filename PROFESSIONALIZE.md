# Cleanup queue

Work that needs a careful pass before anything is public. Ordered by whether it
blocks publication. Each item lists the target form, not just "clean it up."

NOTE: none of this blocks cryptographic timestamping. Stamp files as they are.

---

## 1. mirage-account extraction — BLOCKING

The Mirage monorepo has `/home/mattie` in 36 tracked files, the tunnel hostname
in 5, and both account emails in one apiece. No live API keys. mirage-account
must be extracted into its own repo and scrubbed before going public.

Target form:
- No absolute home paths — env vars or XDG defaults
- No emails, hostnames, tailnet names, machine names
- Slot names generic (`work`/`personal` are fine; the emails behind them are not)
- OSI license (MIT unless there's a reason otherwise)
- README per WRITING.md type 4: what it does, the problem, usage, what it does
  NOT do, tested-against status
- CITATION.cff
- git history: check whether scrubbed strings appear in earlier commits. If so,
  start a fresh repo rather than trying to rewrite history.

Why it's first: publishing starts the six-month JOSS clock and gets it into
Software Heritage.

## 2. AI-assistance disclosure — BLOCKING, write once, reuse everywhere

One canonical paragraph, used verbatim on the site, in READMEs, and adapted for
formal venues. Must assign verbs precisely:

  Human: conceived, constrained, decomposed, directed, operated, evaluated,
         interpreted, validated, takes responsibility
  Model: generated, drafted, implemented under instruction, assisted

Must contain, plainly: she does not claim to have manually authored the
implementation code. Ambiguity here is what becomes expensive later.

Failure modes to avoid: vague maximalism ("built with AI"), artificial
minimization ("used as a coding assistant"), coauthor language ("Claude and I
designed"), and apologetic hedging that reads as prompt-operator rather than
architect.

## 3. Site copy — BLOCKING (it's currently Claude's voice)

`content/_index.md` and `content/about.md` are placeholder text written by
Claude. They need Mattie's voice before anyone reads them. Short — a paragraph
each. See deai-v2.md for register.

## 4. Standing overview page — before the third post

Doesn't exist yet. Per WRITING.md type 5: what the system is, what it's actually
for, how the parts relate, what's solid vs in progress vs abandoned, links out.
Revised in place, never appended to. This is the page a hiring manager reads.

DECIDED 2026-08-21: publishes as **Coleoid**. "Mirage" is the internal/dev name
and should not appear in public-facing copy. Memory subsystems keep internal
names (Recollection, Relevance, Salience) for development.

## 5. Dataset preparation — the lead artifact, biggest job

Not a blocker for post one, but it's the highest-value item overall.

- Derive, don't dump. Per-session rows: pseudonymous ID, time bucket, model,
  role, turn count, token/context measures, tool categories, termination class,
  QA outcome, error taxonomy, task class. Raw transcripts stay private.
- Map fields to OpenTelemetry GenAI semantic conventions (gen_ai.* namespace) so
  it loads into standard observability tooling instead of being bespoke.
- Schema doc + collection-conditions doc + limitations doc.
- Croissant metadata if a NeurIPS Evaluations & Datasets submission is ever the
  target.
- Zenodo deposit with concept + version DOI.

## 6. Salience disclosure rewrite — NOT blocking, do last

Currently ~20,500 words written for a patent attorney: claim-shaped, defensive,
padded with prior art others already hold. Wrong artifact for every purpose
except the timestamp.

Target form is WRITING.md type 3 — a design note, ~1,200 words:
- The constraint that forced the decision
- Options considered, stated fairly
- What was chosen
- What it costs (non-negotiable; a design note with no cost section is a pitch)
- Where it sits relative to named prior art — Letta, Zep/Graphiti, Mem0,
  Cognee, the 2026 consolidation literature, Anthropic's and OpenAI's dream
  architectures
- What would change her mind

Extract ONE mechanism. The strongest candidate is the EWC-analog identity
protection, because the SCM authors explicitly note EWC operates at the
parameter level rather than the memory-architecture level — that gap is the
thing worth writing about.

No novelty claims anywhere in it. The date does the staking; the prose doesn't.

---

## Handoff note for a fresh chat

Items 1 and 3 are mechanical and safe to delegate. Item 2 needs Mattie's
judgment about how she wants to be represented. Items 5 and 6 are substantial
projects, not cleanup — scope them separately, don't fold them into a tidying
pass.
