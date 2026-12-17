---
title: "Where a test suite spends its time: the slowest 1% of tests take 43% of it"
date: 2026-12-17
summary: "Timings from 145 recorded test runs and 82 days of merge-queue rejections show a long, thin tail of slow tests, and a small set of tests that ever stopped a change from landing. Those tests sit disproportionately in that slow tail."
tags: ["testing", "ci", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

If every change has to pass the whole test suite before it lands, the suite's total time is a tax on every change. The usual way to cut it is to run only the tests that matter for a given change. Doing that well depends on two facts about your own suite: where the time goes, and which tests actually catch problems. These are the numbers for Coleoid's suite, taken on 8 December 2026.

## Where the data came from

There were two sources, read without changing anything:

- **The test-run log.** It holds 292 run files from 20 November to 8 December 2026. 147 of them could not run. The other 145 recorded per-test results: 74 full-suite runs, 64 reruns and 7 runs in shuffled order. Per-test timings come from these 145 runs.
- **The merge queue's rejection log.** It runs from 17 September to 8 December 2026, which is 82 days, but it has no entries between late September and mid-October. A change "bounces" when the queue runs the tests against it and sends it back. Ten bounces that each named 179 or more failing tests are left out. All ten fell within nine hours in late November, and seven of them named over 5,000 failing tests each. Every remaining bounce named 20 or fewer failing tests. Rows written by a test fixture rather than by a real landing are also left out, and so are entries that name something other than a test. What remains is 200 bounces of 178 changes, about three-quarters of them from 17 November on.

The suite grew quickly during the timing window, from about 32,600 tests collected per run on 20 November to about 59,100 by 8 December. In all, 59,134 distinct tests appeared at least once.

Adding up each test's average time, across every test that appeared, gives about 16,165 test-seconds, or roughly four and a half hours if the tests ran one after another. That total is a composite. No single run had every test in it, and the real runs on 5 to 7 December each summed to between about 11,400 and 13,500 test-seconds. The shares below are shares of the 16,165-second composite.

## Where the time goes

| Slowest share of tests | Share of summed time | Approx. seconds |
|---|---|---|
| 1% (about 590 tests) | 43% | 7,000 |
| 5% (about 2,960 tests) | 69% | 11,100 |
| 10% | 78% | 12,600 |
| Everything else (fastest 90%) | 22% | 3,600 |

Read the other way round, the fastest 95% of tests take about 31% of the time, roughly 5,000 seconds. On average a test in the slowest 1% takes about 12 seconds, and a test in the fastest 95% takes under a tenth of a second.

The slowest single files:

| File (what it exercises) | Seconds |
|---|---|
| Browser test of a chat reply feature | 874 |
| Browser test of a settings feature | 380 |
| A release gate | 325 |
| A background refresh of a status page | 312 |
| Browser test of a history page | 265 |
| Browser test of a dropped-message path | 235 |
| A fault path in a job runner | 222 |

Those seven files come to about 2,600 seconds, a sixth of the composite. Four of the seven drive a real browser.

## Which tests have ever stopped a landing

In the 82-day window, 271 distinct tests, in 149 files, blocked a landing at least once. That is under half of one percent of the roughly 59,000 tests in the suite on 8 December, though the suite was smaller for most of the window. Of the 271, 32 appeared in three or more bounces, or 29 if repeat bounces of the same change count once. The files that contain the 271 account for about 24% of summed time.

A test-level check made during review joined the two logs. 249 of the 271 blockers could be matched to a timed test. The other 22 never appeared under the same name in the timing window. Of the 249, 92 are in the slowest 5% and 38 in the slowest 1%. Put per test, about 3% of the slowest 5% have ever blocked a landing, against about 0.3% of the rest. That is roughly ten times the rate. Of the 31 matched tests that blocked three or more times, 18 are in the slowest 5%. This check is not part of the stored analysis. It was run three times during review. The first two passes missed the window's last run, which adds three matches, two of them in the slowest 5%. The figures here include them.

## The consequence

The first cut suggested in Coleoid's open design item for test selection has this shape. The fastest 95% of tests would always run, since together they cost about a third of the time. Among the slowest 5%, a change would run only the tests whose code it touches, judged from an import map or from a coverage map rebuilt each night on machines that would otherwise sit idle. The whole suite would still run in the background, and a change that failed it would be backed out automatically. The suite itself stays whole. The system picks which tests apply to each change.

If a change touches none of the slow tests, its summed test time falls to about 31% of the composite. If it touches all of them, it is back at 100%. Where real changes fall in that range hasn't been measured yet. That measurement is part of the written design, which doesn't exist yet.

The check above changes what that design has to get right. The slow tail is where blockers are most likely to be, not least likely. So skipping slow tests is only safe if the import map reliably picks the slow tests a change can break. The background full run and automatic back-out are what catch the cases where it doesn't.

A learned ranking, of the kind usually called predictive test selection, could sit on top of this deterministic floor. It needs per-test history to learn from, and collection of that history started on 9 December 2026.

## What the data can't tell you

- **Wall-clock time.** The figures are summed test-seconds. How long a developer actually waits depends on how the runs are spread across machines, and these numbers don't cover that.
- **Who ran the tests.** 138 of the 145 runs were on one machine, so most per-test averages come from a single machine. 64 of the 145 were full reruns of code that had already been run, most of them after a failing run, so those stretches count twice in the averages.
- **Real failures or flaky ones.** A bounce means a test failed against a change. These logs don't separate a test that caught a real regression from one that failed for unrelated reasons.
- **How representative the windows are.** Timings cover about three weeks, during which the suite nearly doubled. The rejection window is about twelve weeks, but it has a three-week gap, and most of its bounces come from the last three weeks.

The open question is whether an import map would have picked each blocking slow test for the change it blocked. If it would have, the selection rule loses little. If it wouldn't have, those are exactly the failures that would land first and get caught only by the background run.

## Sources

- The tracking note for the test-selection design work. It summarises a read-only analysis of the test-run log (20 November to 8 December 2026) and the merge queue's rejection log (17 September to 8 December 2026). It gives the time distribution, the slowest files, the blocker counts, the blockers' 24% share of time and the suggested selection shape.
- The stored timing aggregate behind that note, and the two logs themselves, all read again during review. The corrected run counts, per-run sums, suite growth, blocker counts and the test-level join come from that rereading.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 1 independent reviewer (a single report covering evidence, privacy and release bucket; the report does not name its model family), blind to any other review.
Bucket: NO-GATE. This is a technical measurement write-up under Coleoid's name, labelled as Claude-written. It is not in Mattie's first-person voice, says nothing about her personally, and describes a suggested design without committing her to it. It describes no open security hole. The test-fixture rows left out of the rejection counts are only mentioned as an exclusion. The privacy reader found nothing personal to remove, and none was removed.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1: "145 full-suite runs on each node" misreads the source, where "node" means a test, not a machine. The 145 runs are not all full-suite runs. | MUST | FIXED. Re-checked the stored timing aggregate's run metadata. 147 of the 292 files could not run. The 145 that ran were 74 full-suite runs, 64 reruns and 7 shuffled-order runs. The body and the summary line now say this. |
| Evidence | F2: no single run summed to 16,165 test-seconds. It is a sum of per-test averages over every test seen. | MUST | FIXED. Recomputed 16,164.6 s as the sum of per-test means over all tests seen. Summed durations in the raw run files for 5 to 7 December come to 11,359 to 13,474 s per run. The post now calls the figure a composite, gives the real per-run range and says the table's shares are shares of the composite. |
| Evidence | F3: blocker counts (276 tests, 154 files, 36 with 3+) include test-fixture rows and a non-test entry. | MUST | FIXED. Re-counted from the rejection log. Fixture rows and entries that are not tests were dropped. Result: 271 tests, 149 files, 32 with three or more bounces, 29 when repeat bounces of the same change count once. The post now uses these numbers and states the counting rule. |
| Evidence | F4: the excluded "mass bounces" are single bounces naming very many failing tests, not many changes rejected together. | MUST | FIXED. Re-checked: ten bounces named 179 to 7,938 failing tests each, all within about nine hours in late November. The next-largest named 20. The post now describes them that way. Seven of the ten named over 5,000. |
| Evidence | F5: the slowest 5% sum to 11,100 s, not 11,200. | MUST | FIXED. Recomputed 11,098 s (68.7%). Table updated. |
| Evidence | F6: the suite nearly doubled during the timing window, and the blocker-rate denominator doesn't match the blocker window. | SHOULD | FIXED. Run headers show 32,637 tests collected per run at the start and 59,078 at the end. The post gives the growth, says that 59,134 distinct tests appeared, and gives the blocker rate against the 8 December size with a note that the suite was smaller for most of the window. |
| Evidence | F7: the draft calls whether blockers sit in the slow tail unchecked, but leaves out the source's figure that their files are 24% of time. A test-level join shows the blockers are over-represented in the slow tail. | SHOULD | FIXED. The 24% figure is confirmed in the tracking note and reproduced as 23.7%. The revision pass reran the test-level join read-only: 249 of 271 blockers matched, 92 in the slowest 5% and 38 in the slowest 1% (the reviewer had 39), and 18 of 31 matched repeat blockers in the slowest 5%. The post reports this, labels it as a review-time check that is not in the stored analysis, and rewrites the consequence and open-question paragraphs to match. |
| Evidence | F8: the 82-day rejection window has a three-week hole and few early events. | SHOULD | FIXED in part. Confirmed: nothing from late September to mid-October. My recount gives 200 counted bounces of 178 changes, about three-quarters of them from 17 November on. That differs from the reviewer's "182 changes" and "about 30 rows before 17 November" (I count 52 real rows before then), so the post uses my figures. |
| Evidence | F9: timings include many reruns and come almost entirely from one machine. | SHOULD | FIXED. Confirmed 138 of 145 runs on one machine and 64 reruns. Added a caveat bullet. |
| Evidence | F10: internal feature names in the slowest-files table are opaque to outside readers. | NIT | FIXED. Replaced them with generic descriptions of what each file exercises. The browser/non-browser split is kept. |
| Evidence | F11: "the shape proposed for Coleoid" leaves its status unclear. | NIT | FIXED. Now "the first cut suggested in Coleoid's open design item for test selection". The tracking item is confirmed still open. |
| Privacy | No personal details, private names, paths or session ids in the draft. The authorship line is honest. The note block must stay. | none | No change needed. The authorship line is updated to say the post was checked by an independent review panel. The note block is kept. |

Counts: 11 findings FIXED (one of them in part, using the revision pass's own recount), 0 DECLINED.

### Open questions
- The test-level join of blockers to timings was done only during review and is not saved as a stored analysis. It should be rerun and saved before the design relies on it.
- Whether an import map would have picked each blocking slow test for the change it blocked is unmeasured, and the post says so.
- The expected time saving for real changes is unmeasured until the written design exists.

### Edits after the final check
- The checker asked to replace the "Who ran the tests" sentence saying the 64 reruns followed failing runs and so over-sampled failure-prone tests, because 16 of the 64 followed a passing run and every rerun covers the whole suite. Re-checked against the raw run files: pairing each rerun with the latest earlier suite run of the same code gives 44 after a failing run, 16 after a passing run and 4 with no earlier suite run, and each rerun collected the same number of tests as its suite run. The sentence now reads, verbatim as the checker gave it: "64 of the 145 were full reruns of code that had already been run, most of them after a failing run, so those stretches count twice in the averages."

### Edit after the final check (coordinating reviewer, 17 December 2026)
- The second final check re-ran the test-level join over all 292 timing files and found three blockers that the earlier passes missed: they were timed only in the window's last run. The post's join paragraph and the F7 row now give the checker's figures (249 matched, 22 unmatched, 92 in the slowest 5%, 38 in the slowest 1%), using the checker's own wording. The rates and conclusions are unchanged. No other text was changed.
