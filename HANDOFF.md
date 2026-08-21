# Handoff prompts

Paste one per fresh chat. Each is self-contained.

---

## A. mirage-account extraction (do this one first, and read it before running)

> I need to extract a tool called `mirage-account` from a private monorepo at
> `~/mirage` on prime-worker into its own public repo, scrubbed of anything
> personal. You have shell access via the PRIME WORKER MCP.
>
> Context: the monorepo has `/home/mattie` in 36 tracked files, a tunnel
> hostname in 5, and two account emails in one apiece. No live API keys. The
> extracted tool must be safe to publish.
>
> What mirage-account does: swaps Claude Code OAuth credentials between two
> named account slots by moving `.credentials.json` and the matching identity
> between a config directory and a credential store.
>
> Do this:
> 1. Find every file mirage-account depends on. Show me the list before copying.
> 2. Copy into `~/mirage-account/`. Do not modify anything in `~/mirage`.
> 3. Scrub: no absolute home paths (use env vars / XDG defaults), no emails, no
>    hostnames, no tailnet or machine names. Slot names `work`/`personal` are
>    fine; the emails behind them are not.
> 4. Add MIT LICENSE, CITATION.cff, and a README covering: what it does, the
>    problem it solves, copy-pasteable usage, what it explicitly does NOT do,
>    and what it's been tested against.
> 5. Fresh `git init` — do NOT carry history over, since scrubbed strings would
>    survive in old commits.
> 6. Before creating the GitHub repo, run a final grep for: /home/mattie,
>    @gmail.com, ebh5znc2yfv1jnm, prime-worker, prime-server, prime-hub,
>    prime-media, mechadoom, brandolini. Show me the results and WAIT for my
>    approval before making it public.
>
> Step 6 is not optional. A leaked credential path in a public repo is not
> undoable.

---

## B. Site copy in my voice

> I have a Hugo site at `~/mattiebrandolini-dev` on prime-worker (live at
> mattiebrandolini.dev). `content/_index.md` and `content/about.md` are
> placeholder text Claude wrote and I want them in my own voice.
>
> First read `~/sync/Obsidian/Bridges/deai-v2.md` — that's my style guide and
> the anti-patterns to avoid. Then read `WRITING.md` in the site repo for what
> the site is for.
>
> Draft both pages as OPTIONS for me to rewrite, not as finished copy. A
> paragraph each. The system publishes as **Coleoid**, not Mirage.
>
> Also draft an AI-assistance disclosure paragraph. Rules: assign verbs
> precisely — I conceive, constrain, decompose, direct, operate, evaluate,
> validate, and take responsibility; the model generates, drafts, and
> implements under instruction. It must say plainly that I don't claim to have
> manually authored the implementation code. Avoid apologetic hedging and
> coauthor language.

---

## C. Dataset derivation (bigger — its own session)

> I want to turn agent-session telemetry into a publishable dataset. Source is
> `~/openpod/data/mirage.db` on prime-worker — 718 worker sessions, 27,467
> turn_pairs. Read it READ-ONLY (`sqlite3` URI `mode=ro`; there's no sqlite3
> binary, use python3).
>
> Derive, don't dump. Per-session rows only: pseudonymous ID, time bucket,
> model, role, turn count, token/context measures, tool categories, termination
> class, QA outcome, error taxonomy, task class. Raw transcripts stay private.
>
> Map field names to OpenTelemetry GenAI semantic conventions (the `gen_ai.*`
> namespace) so it loads into standard observability tooling.
>
> Deliverables: the derived dataset, a schema doc, a collection-conditions doc,
> and a limitations doc. Show me the field list before generating anything.
>
> Note: `chats.turns_indexed` is always 1 and useless — derive turn counts from
> turn_pairs grouped by chat_url.
