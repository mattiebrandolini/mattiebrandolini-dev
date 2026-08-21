# Deep research prompt — publishing & credibility venues for an unaffiliated infrastructure builder

Paste into a fresh research-capable model (Claude, Gemini, GPT). Run separately in each; compare.

---

I need a comprehensive survey of publishing, archival, and credibility-building
options for a specific situation. Be concrete and current. Cite sources with
dates. Today is August 2026 — verify anything that may have changed recently
rather than answering from memory.

## The situation

An independent builder, no academic affiliation, no graduate degree, not
currently employed in tech. For roughly a year she has designed and run a
multi-agent orchestration system on her own hardware — conductor/worker
architecture, QA gates, autonomous session chaining, a memory subsystem — 
directing an LLM to write the implementation while she supplies the design,
constraints, and problem decomposition. She does not write code herself.

Real assets in hand: ~700 logged agent sessions with per-turn telemetry in a
local database; several documented failure modes nobody else has published
(OAuth credential rotation across config directories, an unidentified SIGTERM
killer, context-window distribution data for agent workers); a large corpus of
development transcripts; several small standalone tools; one long unpublished
technical disclosure originally written for a patent attorney.

Goals, in priority order:
1. Build professional credibility that helps her get hired into AI-adjacent work.
2. Establish dated priority on genuinely novel design ideas, without making
   grandiose claims she can't defend.
3. Contribute things other practitioners actually find useful.

Explicit non-goals: patents, monetization, building an audience for its own sake.

Hard constraints: no money to spend, very limited time, no institutional email,
no academic co-authors, no professional network in AI.

## What I already know — go past this

Do not spend the response re-explaining these. Confirm or correct them briefly,
then focus on what is NOT on this list:

- Zenodo (CERN) — free DOI, no review or endorsement, concept + version DOIs
- Software Heritage — SWHIDs, ISO/IEC 18670, auto-crawls public GitHub, CITATION.cff
- JOSS — diamond OA, peer review of paper + software, but requires 6 months of
  public development history including outside contributors
- arXiv — endorsement required for first-time submitters since Jan 2026
- OSF Preprints, figshare
- Distribution: Hacker News, lobste.rs (invite-only), r/LocalLLaMA, r/AI_Agents,
  r/ClaudeAI, r/AutoGenAI, r/MachineLearning, Latent Space Discord, HF Discord
- Canonical-URL syndication to dev.to / Medium

## What I want

### 1. Venues and mechanisms I have not listed
Anything that serves priority, peer review, archival, citation, or credibility
and is open to unaffiliated authors. Include options that are non-obvious or
that people in this position typically don't know exist. Non-US and
non-English-origin options count. Include registries, timestamping services,
notarization, and any mechanism for establishing "I had this idea on this date"
outside the traditional publication system.

### 2. Workshops, benchmarks, and competitions
Which ML/systems venues accept submissions from unaffiliated individuals?
Which explicitly welcome negative results, failure reports, reproducibility
studies, or artifact/dataset contributions rather than novel methods? What are
typical timelines, costs, and attendance requirements? Are there venues where
an operational dataset from a real running system would be a contribution in
itself?

### 3. What actually converts to hiring
Evidence, not folklore. What do people hiring for AI infrastructure, agent
engineering, forward-deployed, or solutions-architect roles actually read and
weigh? Where has an unaffiliated person's public technical writing demonstrably
led to opportunities, and through what mechanism? Distinguish things that
signal competence from things that signal only effort.

### 4. The AI-assisted authorship problem
She directs the work; a model writes the code and could write the prose. What
are current norms, disclosure requirements, and venue policies on AI-assisted
authorship and AI-generated code as of 2026? Which venues prohibit it, require
disclosure, or are silent? What are the reputational dynamics — how do
practitioner audiences actually react to disclosed AI assistance in technical
writing? What disclosure language works and what backfires?

### 5. Failure modes
How does this go wrong? What are the specific patterns by which an unaffiliated
person publishing technical work damages their own credibility — overclaiming,
wrong venue, wrong register, premature publication, engaging badly with
criticism? Include documented cases where possible.

### 6. Sequencing and cadence
Given zero published work today, what order maximizes the goals above? Is there
evidence about publishing frequency, or about how many pieces it takes before
anything compounds? What's the realistic time-to-signal?

### 7. Tooling
Static site generators, syndication automation, DOI minting via API, CITATION.cff
generation, archival automation, analytics that respect privacy, newsletter
options with no cost floor. Prefer things that work from a git repo with CI.

## Output format

For each item: what it is, who can use it, cost, gating requirements, realistic
timeline, and specifically why it does or doesn't fit the situation above.

End with a section titled **"Things you probably haven't considered"** — the
three to five findings you'd most expect to surprise someone who wrote the
"what I already know" list. Be willing to argue that parts of the current plan
are wrong.

## Rules

- No generic content-marketing or personal-branding advice.
- No engagement tactics, no "post consistently," no LinkedIn growth strategy.
- If evidence is weak or you're extrapolating, say so explicitly.
- Prefer primary sources: venue policy pages, submission guidelines, official docs.
- Note anything that changed in the last 12 months.
