# Where things can go

Four layers. They stack — the same work can land on several.

## 1. Timestamp / priority — no gatekeeping

- **Zenodo** (CERN). Upload PDF, get a DOI in hours. No review, no endorsement,
  no affiliation. Concept DOI covers all versions; each version gets its own.
  This is the priority vehicle. CC BY 4.0.
- **Software Heritage**. Archives public source automatically and mints SWHIDs
  (ISO/IEC 18670) derived from content hashes, not URLs — survives repo deletion.
  Public GitHub repos get crawled without asking. Add CITATION.cff to control
  how it's cited. Free priority on code just for being public.
- **OSF Preprints / figshare**. Same shape as Zenodo, less used for software.

## 2. Peer-reviewed, open to unaffiliated authors

- **JOSS** (Journal of Open Source Software). Diamond open access — free to read,
  free to publish. Peer review covers BOTH the paper and the software. CrossRef
  DOI on acceptance. ISSN 2475-9066.
  GATE: needs more than 6 months of PUBLIC development history before
  submission, with active development across that period (they check commit
  distribution) and evidence of releases, public issues and pull requests.
  Outside contributors are "especially welcome, though not essential": a
  single-author project can pass, but it needs SOME evidence of community
  engagement, external use or collaborative input, and a solo project with
  none is rated not acceptable. Solo projects also need tests/CI, docs, a
  CONTRIBUTING file and stated support expectations. Paper is 750-1750 words,
  must describe the software and its research applications, and must not
  focus on research results obtained with it. (Checked against
  joss.readthedocs.io submitting, review-criteria and paper pages, 2026-12-16.)
  CONSEQUENCE: the six-month clock starts when a repo goes public. Publishing
  mirage-account now is what makes a JOSS submission possible later.

## 3. Gated

- **arXiv**. As of 2026-01-21 first-time submitters need endorsement from an
  established arXiv author in the same category. Institutional email is no
  longer sufficient. As an unaffiliated author this means cold-asking strangers.
  Not the first move.

## 4. Distribution

Post lives on mattiebrandolini.dev (canonical). Syndicate with rel=canonical.

- **Hacker News** — widest reach, brutal, unpredictable. Postmortems and
  measurement do well; project announcements don't.
- **lobste.rs** — highest comment quality of any aggregator, invite-only.
  Invites tend to follow from having published technical content. Later.
- **Reddit** — r/LocalLLaMA (local models, rigorous benchmark culture),
  r/AI_Agents, r/ClaudeAI (agent workflows), r/AutoGenAI (multi-agent),
  r/LangChain, r/MachineLearning (research-heavy).
- **Discords** — Latent Space (agents/eval/RAG channels), Hugging Face,
  Ollama and vLLM for local inference.
- **dev.to / Medium** — syndication only, never canonical.

## Recommended stack

1. Post on the site. Canonical.
2. Repo public, OSI license, CITATION.cff. Software Heritage picks it up.
3. Zenodo DOI for anything with a priority claim attached.
4. One syndication target matched to the post's audience.
5. JOSS only after six months of public repo history exists.
