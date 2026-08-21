# Post types

Five shapes. Every piece is one of them. If a draft is two, it's two posts.

---

## 1. Postmortem — something broke

Most common type. Entered from the reader's problem, not the project.

    1. The symptom, concretely. What you saw. 2-3 sentences.
    2. What you thought it was, and why that was reasonable.
    3. Why that was wrong.
    4. The actual mechanism.
    5. How to detect it / what the real check is.
    6. What's still unresolved.

600-1200 words. The wrong turn (2 and 3) is the part that makes it credible.
Never skip it.

Ready: two-holders (credential rotation). Later: SIGTERM/exit-143.

---

## 2. Measurement — here are numbers nobody has

Lowest risk type. No claims to defend.

    1. The question, and why the answer isn't already public.
    2. Where the data came from, how much, over what period.
    3. The numbers. Table or list. Distribution, not just an average.
    4. One consequence that follows from them.
    5. What the data can't tell you.

400-900 words. Mostly table. Resist interpreting past what's there.

Ready: worker-session context distributions + which local models survive.

---

## 3. Design note — why it's built this way

The judgment-demonstrating type. Riskiest, so write these after a few of 1 and 2.

    1. The constraint. What forced a decision.
    2. Options considered — at least three, stated fairly.
    3. What you picked.
    4. What it costs. Non-negotiable; a design note without a cost is a pitch.
    5. Where this sits relative to prior art. Name real systems.
    6. What would change your mind.

800-1500 words. Section 5 is the Dunning-Kruger vaccine: it proves you know
the field exists.

Later: connectome/continuity, sacrosanct vs filterable, churn detection.

---

## 4. Tool page — here's something you can use

Two artifacts: the repo README, and a short /tools/ page pointing at it.

    README:
    1. One sentence: what it does.
    2. The problem it solves, in 2-3 sentences.
    3. Install / usage. Copy-pasteable.
    4. What it does NOT do. Scope limits.
    5. Status: what it's tested against, what it isn't.

    /tools/ page:
    1. Two sentences and a link. Optionally links the postmortem behind it.

README as long as it needs. Tools page under 150 words.

Ready: mirage-account. Existing: paper-blinder (has a README already).

---

## 5. Standing overview — what the system is

NOT a post. One page, revised in place, never appended to. This is the page
someone reads before deciding whether you're worth taking seriously.

    1. What it is, one paragraph.
    2. What it's for — the actual use, not the aspiration.
    3. How it's put together. Components and how they relate.
    4. What's solid, what's in progress, what's abandoned.
    5. Links out to the posts.

600-1000 words, held there by cutting. Update when reality changes.
Never write a "state of the project" post — update this instead.

---

## 6. Retrospective — the arc

The real form, and it is post ~20. It works by borrowing credibility from
everything beneath it. Written first, it has none to borrow. Not now.

---

## Rules that apply to all of them

- One problem per post. Two problems is two posts.
- Enter from the reader's problem, never from the project's history.
- Numbers get a provenance: source, date, how many.
- No novelty claims. Ever. Let readers reach that on their own.
- Name adjacent prior art when it's relevant.
- End on something unresolved rather than tying a bow.
- Order doesn't matter. That's the point — it's what makes shipping possible.
