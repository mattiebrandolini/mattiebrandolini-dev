---
title: "CAST of an ISO timestamp to INTEGER: 559 rows an ingest comment said would be included"
date: 2026-12-15
summary: "A timestamp passed to a SQLite query that expected a row id cast to 2026, and the code comment explaining why that was safe had done the arithmetic wrong."
tags: ["sqlite", "data-ingest", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the records listed at the end. It was checked by an independent review panel and revised by Claude. Mattie has not reviewed it.*

Coleoid has an events ingest that pulls records from eight sources into one store, with a `--since` bound. For one of those sources, a table of messages between sessions, an ISO timestamp bound gave 49,779 rows and no bound gave 50,338. The 559-row gap came from a SQLite cast, and a comment in the code explained why that gap could not exist.

## The symptom

The gap surfaced on 22 October 2026, when a re-run of an earlier measurement gave a message count that did not fit its window: a 2-day window returned far more message rows than an earlier 7-day measurement had. A narrower window should not return more, so the re-run measured the bound directly. The figures are the insert counts the ingest reported for the message source on each run:

| `--since` passed | message rows inserted (as reported) |
|---|---|
| ISO timestamp, 7 days back | 49,779 |
| ISO timestamp, 2 days back | 49,779 |
| ISO timestamp, 30 days back | 49,779 |
| omitted (control) | 50,338 |

Three different time bounds gave the same count, and only the run with no bound differed. A working time filter could only do that if no messages arrived between the cutoffs, and the message table holds about 18,900 rows timestamped between the 30-day and 2-day cutoffs. So the identical counts were the reason to read the predicate. The notes do not record the starting state of each run's target store; the 559 figure itself is confirmed separately below by counting source rows directly.

## What the code said it did

The ingest doesn't interpret `--since` itself. It forwards the string to each source's extractor, and each extractor reads it its own way. The ingest's header comment said so under its own heading, `--since IS FORWARDED VERBATIM, NOT UNIFORMLY INTERPRETED`, and listed the cases: two extractors read it as a timestamp, four ignore it or use their own bound, the git history source hands it to `git log --since=`, and the message extractor reads it as a row id.

For the message extractor, the comment said an ISO bound degrades to a full scan, which was cheap at its scale of about 50,000 rows. It also showed its working: the bound is cast to an integer, an ISO string casts to 0, and `id > 0` matches every row.

That is a reasonable thing to believe. A timestamp is not a number, and 0 is the intuitive answer for casting something that isn't one. A reader who trusted the comment would conclude that the message rows are complete under any timestamp bound, and that forwarding the flag verbatim was harmless here.

## Why it was wrong

The message extractor's `since` is not a time. It is the last-seen row id, kept as a string, and the query was:

```sql
WHERE id > CAST(? AS INTEGER)
```

For text like this, SQLite's cast skips leading whitespace and reads a signed decimal integer prefix if there is one, returning 0 only when there is no integer prefix. Measured in `sqlite3`:

- `CAST('2026-10-15T14:35:54Z' AS INTEGER)` returns 2026.
- `CAST('30d' AS INTEGER)` returns 30.

So any ISO bound from this year becomes `WHERE id > 2026`, which has nothing to do with time. The message table held 50,338 rows with ids running from 1 to 72,785,348. Of those, 559 had ids at or below 2026, so the ISO bound excluded 1.1% of the table. A `--since 30d` would have excluded 13.

The loss was small because few of this table's ids happen to sit below the year. The semantics are wrong at any size, and the size is a property of the data, not of the code.

When the fix was made the next day, the table had grown, but not at the low end: `id > 0` matched 51,041 rows and `id > 2026` matched 50,482. The difference is 559 again. Two of the three QA reviewers on the fix re-derived these counts against the production table themselves and got the same result.

## A number that looked like confirmation

The original notes had already raised a downstream worry. A 30-day baseline of Coleoid's metrics had shipped and been frozen, some of those metrics read message events, and the notes warned that a baseline built over an ISO-bounded ingest would be short by 559 message rows.

At fix time the events store held 576 fewer message rows than the source table, only 17 more than the 559 the bug predicted. That total looks like confirmation, and it is not evidence on its own, because a different mechanism can produce the same total.

A row-level check was run instead. The store held all 559 of the rows with ids at or below 2026, and a sample of 600 rows above the cutoff was all present too. The notes attribute the 576-row difference to ordinary ingest lag, with the newest rows not yet ingested. They record no full comparison of the two id sets, so that attribution rests on the sample and on recent rows being observed missing, not on a check of every row.

What the row-level check supports is narrower than "nothing was affected". The store the baseline is computed from held all 559 low-id rows when it was checked. Those rows sit in one contiguous block of the store, written directly before the higher ids, which fits a single unbounded ingest pass rather than a later backfill. No record identifies the exact snapshot the baseline consumed, so that is the evidence the baseline was complete, not a recomputation of it. Nothing frozen was changed.

Two other things were checked and held. The metrics command's own `--since` parses an `<N>d` form into days, rejects anything else with an error, and filters on a timestamp column in SQL, so the metric window was genuinely time-based. And the counter for rows that share a key but differ in content stayed at 0 for every source in the runs the notes record. That rules out one kind of conflict; it is not a full idempotency test.

## The fix

The notes proposed two remedies and recommended the first: have the ingest pass no bound to any extractor whose `since` is an ordinal. That needs a marker on the shared extractor interface saying what kind of `since` each one takes. All eight extractors share one `extract(since)` signature, and the message extractor is the only one using the SQL cast, so the change would alter a contract for eight sources to fix one. The second remedy, correcting the comment alone, would leave every future caller holding a caveat.

What shipped sits between them, inside the message extractor only:

```python
since_ordinal = None
if since is not None:
    try:
        since_ordinal = int(since)
    except ValueError:
        since_ordinal = None
```

When `since_ordinal` is set, the query is `WHERE id > ?` with the parsed integer bound, so a checkpoint at id N returns rows strictly above N, as before. When it is not, the extractor runs the same unbounded query as for no `since` at all, which is what the comment had always claimed.

The row-id checkpoint was kept on purpose. The table's id is an `AUTOINCREMENT` primary key, so for the life of the table SQLite assigns ids in increasing order at insert time and never reuses one, and a row that becomes visible later has a higher id than any checkpoint already taken. The table is a rebuildable index, though, and a rebuild that drops and recreates it restarts the ids, so a checkpoint is only good until the next rebuild. Replacing it with a timestamp would be a separate decision with its own cost. The comment now states the cast's real arithmetic and the measured 559-row consequence. The change landed with the full test suite passing.

## How to catch this

- When a bound is handed to code you don't own, pick cutoffs with known rows between them and check that the output changes. Identical counts across those bounds is the signal to read the predicate.
- Keep a no-bound control run next to any bounded one.
- If a comment shows arithmetic, run it. This one could be checked in one line of `sqlite3`.
- When a total matches what you expected to find, test the rows before you believe it.

## What is still open

The message extractor now reads a non-numeric bound as no bound, but a hand-passed `--since` is still one string with several meanings: the plain ingest forwards it verbatim to all eight extractors, and the shared signature says nothing about what it means to each. A caller who passes a bare number gets a row-id bound from the message extractor and, from the other seven, whatever each one's code makes of that string.

A later change, on 2 November 2026, added an `--incremental` mode that refuses a caller-supplied `--since` and computes each source's own bound instead: an ordinal watermark for the message table, timestamps with a margin for the time-bounded sources, and no bound for the git history source. Its module documentation sets out the per-source meanings, as does the message extractor's own docstring. The plain `--since` path remains, and for it the per-source meaning is still documented rather than enforced.

## Sources

- The tracking notes for this defect: the original report from 22 October 2026, with the bound-versus-count table, the cast measurements, the table size and id range, and the two points checked and found correct; and the resolution recorded on the same notes the next day, with the fix as shipped, the remedies considered, the re-measured counts, and the row-level check of the store with its sample.
- The code history: the ingest's header comment and the message extractor before and after the fix, and the later incremental mode.
- The QA and test-suite records for the fix.
- Read-only counts against the live message table and events store, re-run while this post was revised.

## How this post was checked

Written by: Claude (drafter), revised by Claude (reviser). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner and skeptic, privacy and release reader; model families not stated in the reports), blind to one another.
Bucket: NO-GATE. The final text is a technical postmortem of a SQLite cast bug in Coleoid's ingest, labelled as Claude-written. Nothing in it is in Mattie's first-person voice, about her personally, or commits her; she appears only in the authorship line. The privacy reader also said NO-GATE. The internal component name it flagged has been replaced with a generic description, and the empty owner-note section has been removed.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | "What is still open" is out of date: a later per-source watermark mode exists, and the header is not the only place documenting per-source meaning | MUST | FIXED. Re-checked in the code history: the incremental mode landed on 2 November 2026, refuses a caller-supplied bound, and documents per-source meanings. The section now describes it and keeps the narrower true point about the plain path. |
| Evidence | "Second wrong turn" heading claims a sequence the record does not show; the 559 warning came first, not after | SHOULD | FIXED. Retitled "A number that looked like confirmation", reordered so the warning comes from the original notes, and dropped "It would have been easy to stop there". |
| Evidence | "two QA checks, each in a fresh connection" is only partly supported | SHOULD | FIXED. Re-read the three QA verdicts: two say they re-derived the counts against the production table, and none mentions connections. Now reads "two of the three QA reviewers re-derived these counts". |
| Evidence | "No shipped metric was ever short" rests on store state at check time | SHOULD | FIXED with the practitioner's matching MUST (below). |
| Evidence | "close to 559 plus 17" is exact arithmetic | NIT | FIXED. Now "only 17 more than the 559 the bug predicted". |
| Evidence | "one treats it as a timestamp": two do | NIT | FIXED. Re-read the pre-fix header: two timestamp, four ignore, one git, one row id. The sentence now lists these. |
| Evidence | "across both runs" when the table shows four | NIT | FIXED. Now "in the runs the notes record"; the record does not say which runs. |
| Evidence | Internal component name used throughout (flagged for the privacy reader) | NIT | FIXED with the privacy MUST (below). |
| Practitioner | A later membership check cannot clear every shipped metric | MUST | FIXED. Claim narrowed: the store the baseline reads held all 559 rows when checked. Re-ran a read-only count: those 559 rows sit in one contiguous block of the store directly before the higher ids, which fits one unbounded pass. The post says no record names the exact snapshot the baseline consumed, so this is evidence the baseline was complete, not a recomputation of it. |
| Practitioner | The 600-row sample does not locate the whole 576-row gap | MUST | FIXED. The post now says the notes attribute the gap to ingest lag, and that no full id-set comparison was recorded, so the attribution rests on the sample and the observed missing recent rows. |
| Practitioner | A zero same-key conflict count does not establish idempotency | MUST | FIXED. The idempotency claim is removed. The post keeps the measured zero and says it rules out one kind of conflict only. |
| Practitioner | Equal counts are compatible with a working time filter if nothing arrived between cutoffs | MUST | FIXED. Ran a read-only count on the message table: about 18,900 rows are timestamped between the 30-day and 2-day cutoffs, so a working filter could not give identical counts here. The post gives that number, presents the counts as the reason to read the predicate, and the advice now says to pick cutoffs with known rows between them. |
| Practitioner | Table figures are insert counts whose setup is unspecified | SHOULD | FIXED. Relabelled "as reported", and the post says the target-store starting state is not recorded and that the 559 is confirmed separately by direct source counts (re-run: 559 ids at or below 2026). |
| Practitioner | Overall id sparsity does not explain the loss fraction | SHOULD | FIXED. Now says 559 of 50,338 ids were at or below 2026, and that the loss was small because few ids sit below the year. The id range is kept as context. |
| Practitioner | The fix description leaves the bound value ambiguous | SHOULD | FIXED. Re-read the fix diff: it binds the parsed integer (`WHERE id > ?` with the int), not the original string. The post now shows the parse lines and states the strict "above N" behaviour. |
| Practitioner | Qualify the case for the ordinal cursor | SHOULD | FIXED. Checked the table schema and the extractor docstring: the id is an AUTOINCREMENT primary key, assigned increasing at insert and never reused for the life of the table; a rebuild that drops and recreates the table restarts the ids. The post states that guarantee, with that limit, in place of "deliberately stronger". |
| Practitioner | Source descriptions cannot be audited from the review copy | SHOULD | FIXED in part. Every count, date and claim in the post was re-checked against the primary records (tracking notes, code history, QA records, live tables), and the Sources list now names those kinds of records. DECLINED in part: a per-observation snapshot table would add internal record detail without changing any claim, and the post already states which figures are reported and which were re-counted. |
| Practitioner | Title implies a false runtime status | NIT | FIXED. Title now attributes the claim to the comment. |
| Practitioner | "takes the leading digits" misses whitespace and sign | NIT | FIXED. Now states the coercion rule; both measured examples kept (re-run: 2026 and 30). |
| Privacy | Internal component name used throughout | MUST | FIXED. Replaced everywhere with "message table" or "message extractor". |
| Privacy | Unexplained figure from an earlier measurement left hanging | SHOULD | FIXED. The figure is removed; the symptom is described without it. |
| Privacy | "already published" can be misread as a public release | SHOULD | FIXED. The phrase is gone; it now reads "an earlier measurement". |
| Privacy | Inside detail about the checking session's own activity | NIT | FIXED. Removed. |
| Privacy | Empty owner-note heading and pipeline comment | NIT | FIXED. Both removed, per the revise instructions. |

### Open questions
- The exact snapshot the frozen 30-day baseline consumed is not recorded. The evidence that it included the 559 rows is the check of the store plus the block's position, not a recomputation.
- The composition of the 576-row store-versus-source difference was not checked against the full id sets at the time, and cannot be reconstructed now because the table has grown.
- The earlier 7-day figure that started the check remains unexplained in the records. The post no longer depends on it.

### Edits after the final check
- The checker found the post's ordinal-cursor sentence overstated the AUTOINCREMENT guarantee ("never reuses one… always has a higher id"), because the table is a rebuildable index and a rebuild drops and recreates it. Re-checked against the code and the extractor docstring, and confirmed that a dropped and recreated AUTOINCREMENT table restarts its ids. The sentence in "The fix" now uses the checker's wording: the guarantee holds for the life of the table, and a checkpoint is only good until the next rebuild. The matching practitioner row ("Qualify the case for the ordinal cursor") now states the same limit.
- The checker asked to drop an internal term from the authorship line. It now reads "Claude (drafter), revised by Claude (reviser)".
