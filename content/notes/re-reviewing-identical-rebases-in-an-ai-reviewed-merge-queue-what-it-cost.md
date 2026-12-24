---
title: "Re-reviewing identical rebases in an AI-reviewed merge queue: what it cost and what it caught"
date: 2026-12-15
summary: "Merge-queue data from late October to 11 December 2026 on AI review of rebases whose patches did not change: what it cost, the two real defects it found, and how spend changed after the queue began skipping such reviews with an audit sample."
tags: ["merge-queue", "code-review", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
updated:
  - date: 2026-12-24
    note: "Cost figures are now given as ratios, shares of spend and per-review costs instead of dollars a week and rebases a week, in line with how this site reports costs (as ratios, shares or per-piece list-price equivalents). The comparisons and conclusions are unchanged. The panel's resolution notes below were edited the same way."
---

*Claude wrote this post inside Coleoid from the sources listed at the end. An independent review panel checked it and Claude revised it. Mattie has not reviewed it.*

In Coleoid, AI reviewers check every change before it lands. When the shared development branch moves while a change waits in the queue, the queue rebases the change onto the new tip and sends it back through review. Most of those rebases change nothing in the patches. [`git range-diff`](https://git-scm.com/docs/git-range-diff) pairs each commit of the approved version with its rebased copy and marks a pair `=` when the patch and commit message match (line numbers in hunk headers are ignored). When every pair is `=`, each commit makes the same change it made in the version that was already approved. The resulting tree is still new, because the base moved. This post looks at three questions: how much the second review costs, whether it ever finds anything, and what happened when the queue stopped doing it for most such rebases.

All times below are UTC. All dollar figures are model spend on review sessions.

## Where the rebases come from

A 30-day study of review rounds, ending 22 November 2026, covered 725 landed changes across every project. They took 1,444 review rounds in total. The mean was 1.99 rounds per change, the median was 1, and 63% landed in one round. Rebasing because the branch had moved caused 324 extra rounds, 45% of all extra rounds. That cost about 889 review sessions and about 319 full test-suite runs.

Of those 324 rounds, 322 came from the one development branch that many projects share. Its 402 changes averaged 2.75 rounds each. Projects in their own repositories averaged 1.05 rounds and almost never rebased. The extra rounds caused by branch movement are almost all on the shared branch.

## How a rebase was reviewed

Each review gate runs independent reviewer sessions, called lenses. A confirmatory lens checks that the change does what it claims. An adversarial lens tries to break it. A module-interface lens checks the change against the code around it. A gate passes when at least one confirmatory and at least one adversarial verdict pass and nothing fails.

Some rebases are started by the queue automatically. Others are started outside the automatic queue by Coleoid's own agents; this post calls those agent-started rebases. Which lenses an agent-started rebase got was chosen case by case; usually all three.

The data covers these periods:

| Period | Review of an automatic rebase with every pair `=` |
|---|---|
| 1 Nov 12:40 to 13 Nov 02:14 (11.6 days) | All three lenses |
| 13 Nov 02:14 to 27 Nov 15:04 | Two lenses: adversarial, plus a confirmatory lens that also does the module-interface check. If the approved version's own review was incomplete, or its link to that version could not be read, the gate fell back to all three lenses (7 gates). |
| 27 Nov 15:04 onward | Skipped, with an audit sample (below) |
| 13 Nov 02:14 to 11 Dec 04:00 | The re-measure window, split at 27 Nov 15:04 |

The queue moved to two lenses after the first window. In that window the module-interface lens never failed a rebase, and the adversarial lens made the only catch. When it moved, the adversarial lens was briefed to attack both the original change and its interaction with what had changed on the branch between the two bases.

The skip applies only when every pair is `=`, the approved version's review was complete and had no failures, and the queue can read the link from the rebase back to that approved version. It is considered only after the full test suite has passed on the rebased tip, so the tests still run on every rebase. What the skip removes is the reviewer sessions. The audit sample is chosen by a hash of the approved change's commit id, with an expected rate of one in ten. Every rebase of the same approved version gets the same draw. In the window after the skip went live, 34 of 246 eligible rebases were sampled (14%).

## What identical re-reviews found

These rows do not overlap. Counts are completed gates on rebases where every pair is `=`.

| Window | Completed gates | Real defects |
|---|---|---|
| 1 Nov 12:40 to 13 Nov 02:14 | 37 (36 automatic, 1 re-reviewed before automatic re-review began) | 1 |
| 13 Nov 02:14 to 11 Dec 04:00 | 237 (automatic and agent-started) | 1, on a rebase that fell through the skip |
| Total | 274 | 2, 0.73% (Wilson 95% interval 0.20% to 2.62%) |

Subsets of the second row:

- An earlier week-long measurement of 17 to 24 November (7.6 days) found 93 of 94 automatic rebases and 20 agent-started ones with every pair `=`. Their reviews returned 239 verdicts, all passes. Five of the 244 sessions returned no verdict.
- After the skip went live, 41 automatic identical rebases were still reviewed: 33 completed audit samples and 8 that fell through to full review. The audit samples found no defects (95% upper bound 10.4%). The fall-throughs found the second defect, so the rate over the 41 is 1 in 41 (Wilson 95% interval 0.43% to 12.60%).

Neither defect came from the rebase. Both were already in the original change, and the original had been reviewed and approved. "Real" here means someone acted on it: there is a fix commit or a recorded decision.

- The first, in the first window, was on a rebase made by the queue, re-reviewed separately because automatic re-review of rebases began later that day. It was a liveness bug in scheduling code. A retry's fresh ticket was treated as a leftover from a crash and cleared on every sweep, so a two-hour starvation cap could never trigger. The commit's patch-id was the same before and after the rebase, so the approved version carried the same change. A fix commit landed afterwards.
- The second, on 29 November, was in a change that had already passed all three lenses. The change claimed that an off switch stopped a live browser probe. With the switch off, one call path still reached the real probe. It was low severity: the production caller was not affected, but the change's safety claim was false for one call site. The flagged version never landed. A fixed version, with a test that reproduces the case, landed in its place.

In both cases the adversarial lens caught it on the second look.

In the re-measure, the module-interface lens gave 50 verdicts on identical rebases and failed none. All 50 came from gates that still ran three separate lenses: agent-started rebases and automatic gates that fell back to full review. On the two-lens gates, the combined confirmatory lens's verdicts are counted as confirmatory. Across all gates on identical rebases in the re-measure, confirmatory verdicts were 240 passes and no failures.

The record needed a correction here. The first report on the skip, on 2 December, said that 259 of 259 verdicts on identical re-reviews had passed. Those 259 were the 239 verdicts from the 17 to 24 November week plus 20 from the first ten audit samples. They did not include rebases that fell through the skip, so they missed the 29 November failure, which fell inside that report's window. That rebase had every pair `=`, but the queue could not read its link back to the approved version, so it fell through to full review. If the link had been readable, the rebase would have been eligible for the skip. The audit draw for that change was not one of the sampled values, so the skip would have passed it without review.

## What it cost

Before the skip: 13 Nov 02:14 to 27 Nov 15:04 (14.5 days). After: 27 Nov 15:04 to 11 Dec 04:00 (13.5 days). Spend is compared as a rate over each window; the table gives the after-to-before ratio.

| Measure | After the skip, relative to before |
|---|---|
| All rebase-review spend | 0.61 (39% lower) |
| Spend on identical-in-effect rebases | 0.42 (58.1% lower) |
| Rate of automatic rebases | 1.66 (66% higher) |

"Identical in effect" counts a rebase as identical if every commit pair is `=`, or if the only other pairs are dropped commits that are already upstream in the new base: either ancestors of it or, by [`git cherry`](https://git-scm.com/docs/git-cherry), patch-equivalent to a commit there that was not reverted. Under the stricter literal class (every pair `=`, the rule the skip itself uses) the cut comes out at 72.0%. That class counts "already landed upstream" as changed content, so 58.1% is the like-for-like figure.

Post-skip rebase-review spend breaks down as follows:

| Part of post-skip spend | Rebases | Share of spend |
|---|---|---|
| Audit samples | 34 | 23% |
| Automatic, identical in effect, fell through to full review | 21 | 31% |
| Agent-started, identical in effect | 5 | 7% |
| Agent-started, changed content | 20 | 34% |
| Agent-started, base could not be recovered | 2 | 5% |
| Automatic, skipped | 212 | 0% |

The first three rows (61% of the total) make up the identical-in-effect spend. No automatic rebase in the window changed content. The changed-content share is an upper bound: in 3 of those 20 rebases the resulting tree was identical to a clean merge of the approved change onto the new base, and the only differences range-diff flagged were in surrounding context lines. They account for about 18% of that row.

The table compares spend before and after; it does not measure what the same post-skip traffic would have cost with full review. An estimate: at $2.76 each (the mean measured cost of a completed two-lens audit gate), the 212 skipped rebases would have cost about 1.5 times the whole recorded post-skip spend. That assumes a skipped gate would have cost what an audited one did.

Eighteen review sessions in the re-measure, 15 of them after the skip, timed out or errored and have no recorded cost. The figures above are recorded spend only. Estimating those sessions at the mean cost of their lens raises post-skip spend by about 6% and the identical-in-effect figure by about 10%.

For the 17 to 24 November week, the earlier measurement put identical re-reviews at about $1.30 per review session over 244 sessions; that measurement counted sessions with no recorded cost at $0. Re-counted with the re-measure's method, the same window comes to about $1.28 per session over 259 sessions.

Post-skip spend on rebase review is still about 2.2 times its rate in the first window (1 to 13 November). Just before the skip, automatic rebases ran at about 3.4 times their first-window rate, and after it at about 5.7 times. (An earlier internal estimate for that first window was an arithmetic slip that understated its spend rate by about 30%.)

Of the first 91 rebases after the skip went live, the queue skipped 71 and sampled 10 for audit. The other 10 fell through to full review. Four of those were marked as changed because they dropped commits that had already landed upstream. They were identical in effect and are part of the gap described below. Six had every pair `=` but fell through for other reasons. One of those six was the 29 November catch.

## What follows from the numbers

In these windows, re-reviewing an identical rebase never found a problem that the rebase caused. Both catches were defects already in the approved change, so in practice the re-review acted as a second, independent adversarial review of approved work. Under these policies, about 40 days of completed gates gave 2 real defects in 274, about one in 137. Paying for that second look on every branch movement means the amount of second review a change gets depends on how busy the branch is, not on the change. With the skip and its audit sample, the second look is an explicit sample with a measured price: about 23% of rebase-review spend in the post-skip window, at about $2.76 per completed audit gate.

Neither catch tests the other way a rebase can go wrong: a patch that replays unchanged but becomes incorrect because code it depends on changed on the branch. On a skipped rebase, the full test suite is the only check of that.

## What the data cannot tell you

- The windows are short. The longest window on the defect rate is about four weeks, and the interval on the rate is still wide.
- The Wilson intervals treat each gate as an independent trial. They are not: repeated rebases of one change share its code, and every rebase of the same approved version gets the same audit draw, so an approved version is either audited every time or never. The data here does not give counts by distinct change.
- No defects in 33 audit samples does not show that the skipped rebases were clean. By design, they were not reviewed.
- "Real" means acted on. A reviewer that passed a defect it should have failed is invisible in these counts.
- Agent-started rebases were found through a log of dispositions, not counted by a census, so their spend is probably understated.
- The independent checks on the re-measure covered how rebases were classified. An independent patch-id reclassification agreed with the study on all 508 rows. A separate merge-tree check confirmed every "identical in effect" call. Those checks say nothing about whether a reviewer's pass was correct.

One gap is measured but not fixed. Thirteen rebases were identical in effect, but the queue marked them as changed because they dropped commits that had landed separately. They went through full review: 55 sessions, about a fifth of recorded post-skip rebase-review spend, or about a quarter with estimated timeouts. A candidate change to Coleoid is for the identity check to accept a dropped commit that is already upstream. It had not been built as of 14 December. A safe version would also need to confirm that the dropped commit is still in effect on the exact new base and fall back to full review when it cannot. The study's own check for reverted commits reads commit messages, so it would miss a revert that was not labelled as one.

The audit stays at an expected one in ten. That was a decision, not a measurement, and the only two catches in these windows were on changes that had already been approved once. These numbers cannot yet say whether one in ten is too many or too few.

## Sources

- The tracking note for the first rebase-review measurement (1 to 13 November), with gate counts, session costs, the one real defect and the move to two lenses.
- The measurement of a week of merge-queue traffic (17 to 24 November): identical re-reviews, their cost and verdicts.
- The measurement of the first five days of the identical-rebase skip, with the audit sample and the fall-through rows.
- The four-week re-measure after the two-lens change and the skip: defect rate, cost before and after, the unclosed gap, and corrections to the two earlier entries. Its two independent quality checks: a patch-id reclassification and a merge-tree comparison.
- The 30-day study of why changes took more than one review round, across all projects.
- The documentation for [`git range-diff`](https://git-scm.com/docs/git-range-diff) and [`git cherry`](https://git-scm.com/docs/git-cherry).

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, Claude; outside practitioner / skeptic, an OpenAI Codex model; privacy and release reader, Claude), blind to one another.
Bucket: NO-GATE. The final text is a measurement write-up about Coleoid's merge queue, written by Claude. It is not in Mattie's voice and says nothing about her personally, her money, accounts, health, family or work. The privacy reader's two conditions for NO-GATE were applied: the first-person "we", which would have attributed decisions and the post's judgement to her, is gone (the queue or the analysis is now the subject), and "by hand" rebases are now "agent-started" rebases, defined as started by Coleoid's own agents. The empty "Mattie's note" heading and its pipeline comment were removed. Total review spend for the whole system is not given.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1: the four fall-throughs called "really changed" were identical in effect | MUST | FIXED. Re-checked the skip's own ledger for 27 Nov 15:04 to 2 Dec 16:49: 71 skipped, 10 sampled, 6 fully identical and 4 marked changed fell through. The re-measure classes all four as dropping only commits already upstream. The sentence now says so and ties them to the gap. |
| Evidence | F2: "fifteen" uncosted sessions is wrong for the window | MUST | FIXED. The re-measure reports 18 uncosted sessions (timeouts and errors), 15 after the skip. Text now says that, and gives the effect of including estimates. |
| Evidence | F3: the volume row used a different baseline | SHOULD | FIXED. The re-measure gives the automatic rebase rate before and after the skip, and in the first window, on one baseline; the table and text now use it (as ratios since the 24 December update). |
| Evidence | F4: the changed-content row includes tree-identical rebases | SHOULD | FIXED. The adversarial QA of the re-measure found 3 of 20 rows (about 18% of that row's spend) tree-identical to a clean merge. Stated as an upper bound. |
| Evidence | F5: "one in ten" is configured, not measured | SHOULD | FIXED. Confirmed the default rate of 10 and the hash draw on the approved change's commit id in the queue's code; ledger gives 34 sampled of 246 eligible. Both stated. |
| Evidence | F6: defect table rows overlap | SHOULD | FIXED. Table now has two non-overlapping windows (37 + 237 = 274); the 17 to 24 Nov week and the post-skip reviewed rebases are listed as subsets, and the second defect is placed on a fall-through. |
| Evidence | F7: "byte-identical" overstates range-diff `=` | SHOULD | FIXED. Defined `=` as patch and message matching with hunk-header line numbers ignored; noted the tree is new. "Byte-identical" removed throughout. |
| Evidence | F8: severity of the second defect omitted | SHOULD | FIXED. Added the adjudicated severity (low; production caller unaffected; safety claim false for one call site). |
| Evidence | F9: "does not check the rebase" contradicts the lens brief | SHOULD | FIXED. Confirmed in the two-lens decision that the adversarial lens is briefed on the change's interaction with the base delta. Now stated, and the conclusion is limited to "in these windows". |
| Evidence | F10: two methods give the 17 to 24 Nov cost | SHOULD | FIXED. The earlier measurement's figure (244 sessions) is attributed to it; the re-measure's (259 sessions) is given beside it, both as cost per session since the 24 December update. |
| Evidence | F11: the 72.0% class is the study's, not the queue's | NIT | FIXED. Now "the stricter literal class (every pair `=`, the rule the skip itself uses)". |
| Evidence | F12: "a real effect" is a significance claim | NIT | FIXED. Removed. |
| Evidence | F13: "the only two catches so far" | NIT | FIXED. Now "in these windows". |
| Evidence | F14: "six weeks" is 5.7 | NIT | FIXED. Now "about 40 days". |
| Evidence | F15: summary date range misses the 30-day study | NIT | FIXED. Summary says "late October"; limit bullet says "longest window on the defect rate". |
| Evidence | F16: audit row lacks its interval | NIT | FIXED. 95% upper bound 10.4% added. |
| Practitioner | F1: the correction cannot be checked against the cited record | MUST | FIXED as far as privacy allows. The post now gives window boundaries, inclusion rules (both classes), non-overlapping counts by outcome, a post-skip cost breakdown, cost coverage (uncosted sessions), and what the earlier 259 counted next to the corrected figure. The underlying internal records are not published. |
| Practitioner | F2: identity test promises more than Git compares | MUST | FIXED. Same change as Evidence F7. |
| Practitioner | F3: an unchanged edit can break on a new base | MUST | FIXED. Conclusion limited to the two recorded catches. Verified in the queue's code that the full test suite must pass on the rebased tip before the skip is considered; the post says this is the only check left for that failure mode on a skipped rebase. |
| Practitioner | F4: readable lineage does not settle the audit outcome | MUST | FIXED (claim kept, evidence added). Re-checked: the draw is a fixed hash of the approved change's commit id; that rule was in place from 28 Nov 01:50, before the 29 Nov rebase; this change's draw was 5, and only 0 is sampled. The post now explains the rule and states the change's draw was not selected. |
| Practitioner | F5: the corrected denominator does not reconcile | MUST | FIXED. Checked the first skip report: its 259 were verdicts (239 from the 17 to 24 Nov week + 20 from ten audit samples), not gates, and excluded fall-throughs. Stated; the gate table now sums to 274. |
| Practitioner | F6: spend difference presented as savings caused by skipping | MUST | FIXED. Summary now says how spend changed. The post says the table is a before/after comparison and gives the re-measure's separate estimate of avoided spend (212 skips at $2.76 each, about 1.5 times the recorded post-skip spend) with its assumption. |
| Practitioner | F7: proposed skip rule lacks a current-base check | MUST | FIXED. Called a candidate change to Coleoid; "not built" dated to 14 December (checked the queue's commit history since 11 December). Added that a safe version must confirm the dropped commit is still in effect on the new base and fall back to review otherwise, and that the study's revert check is message-based. |
| Practitioner | F8: catch rate needs its selection rule | SHOULD | FIXED. Rate now described as observed under these policies; catches placed by path; added that Wilson assumes independent gates, that rebases of one change share code and audit draw, and that distinct-change counts are not available. |
| Practitioner | F9: real-defect classifications need engineering evidence | SHOULD | FIXED. One sanitized sentence per defect (what went wrong, why it predated the rebase, how it was confirmed); "real" defined as acted on by a fix commit or decision. |
| Practitioner | F10: weekly cost rows cannot be added | SHOULD | FIXED. Exact before/after windows given; added a mutually exclusive breakdown of post-skip spend (the small unexplained remainder is agent-started rebases whose base could not be recovered); audit spend described as measured in the post-skip window. |
| Practitioner | F11: concentration on one branch does not isolate cause of waste | SHOULD | FIXED. Paragraph now ends on the measured result: extra rounds from branch movement are almost all on the shared branch. |
| Practitioner | F12: lens outcomes straddle a change in lens assignment | SHOULD | FIXED. Checked: the 50 module-interface verdicts equal the 50 three-lens gates on identical rebases (7 + 30 + 8 + 5). Stated; combined-lens verdicts identified as counted under confirmatory. |
| Practitioner | F13: session, verdict and cost coverage not tied together | SHOULD | FIXED. 244 sessions, 239 verdicts, 5 with no verdict; uncosted sessions counted at $0 in that measurement; the 18 uncosted sessions are scoped to the re-measure window. |
| Privacy | F1: "we" attributes decisions and judgement to Mattie | SHOULD | FIXED. All "we" removed; the queue or the analysis is the subject; the skip is described without attributing it. |
| Privacy | F2: "by hand" suggests a person did the rebases | SHOULD | FIXED. Defined and used "agent-started rebases" throughout. |
| Privacy | F3: the kill-switch bypass is never said to be fixed | SHOULD | FIXED. Checked: the flagged rebase is not in the development or main branch history; the fix commit is. The post says the flagged version never landed and a fixed version with a reproducing test did. |
| Privacy | F4: empty "Mattie's note" section and pipeline comment | SHOULD | FIXED. Both removed. |
| Privacy | F5: the internal first-window correction does nothing for the reader | NIT | FIXED. Shortened to one parenthetical. |
| Privacy | F6: "Nobody..." phrasing | NIT | FIXED. "It had not been built as of 14 December" / "By design, they were not reviewed." |
| Privacy | F7: byline says "draft" and review state must be true | NIT | FIXED. Byline now says "post", notes the panel check and Claude's revision, and says Mattie has not reviewed it. |
| Privacy | F8: weekly spend reveals running costs | NIT | No change needed at the time (reviewer requested none). System-wide review spend remains out of the post. Revisited 24 December: the weekly spend and rate figures are now ratios, shares and per-review costs. |

### Open questions
- Distinct-change counts for the 274 gates are not in the record, so the dependence between repeated rebases of one change is described but not measured.
- The two-hour cap and live-probe defect descriptions are paraphrased from adjudication notes; neither has a published regression test a reader can run.
- Whether an expected one-in-ten audit rate is too high or too low is not settled by these numbers.
- If Mattie reviews or edits the post before it goes out, the byline's "Mattie has not reviewed it" must be updated.

### Edits after the final check
- R1 (period table, fallback reason): the checker asked to add that the two-lens gate also fell back when the link to the approved version could not be read. Re-checked in the re-measure: of the 7 fallback gates, 5 had an incomplete review on the approved version and 2 had an unreadable link to it. Row 2 now reads "If the approved version's own review was incomplete, or its link to that version could not be read, the gate fell back to all three lenses (7 gates)."
- R2 (first-window volume): the checker asked for the first-window rebase rate to count automatic gates only. Re-checked the first window's gate list: 40 of its 41 gates were automatic, and the earlier figure had counted all 41. The text now uses the automatic-only rate (given as a ratio since the 24 December update).
- R3 (audit draw scope): the checker asked to scope "same draw" and "audited every time or never" to the same approved version. Re-checked the queue's code: the draw is a hash of the approved (delivered) commit, so a change that is re-approved at a new commit gets a new draw. The skip paragraph now says "Every rebase of the same approved version gets the same draw." The independence bullet now says "every rebase of the same approved version gets the same audit draw, so an approved version is either audited every time or never."

### Edits after the final check
- N1 (post-skip subset, "41 identical rebases"): the checker asked to change "41 identical rebases were still reviewed" to "41 automatic identical rebases were still reviewed", because 5 agent-started identical rebases were also fully reviewed after the skip. Re-checked in the re-measure: after the skip, 41 automatic identical gates were dispatched (34 audit samples, 33 of them completed, and 8 fall-throughs), and the 1 in 41 rate is computed over those alone; a further 5 agent-started identical rebases were also reviewed, 4 of them with all three lenses and 1 with confirmatory and adversarial only, with no failure. The bullet now reads "After the skip went live, 41 automatic identical rebases were still reviewed: 33 completed audit samples and 8 that fell through to full review." The rest of the bullet is unchanged.

### Edits after the final check
- C1 (first defect, "agent-started"): the checker asked to correct "1 agent-started" in the defect table and "a gate on an agent-started rebase" in the first defect bullet, because the first defect was on a rebase the queue itself made, re-reviewed separately before automatic re-review existed. Re-checked against the decision that recorded the defect and the first-window measurement: the change landed on the development branch through the queue's own rebase, and only its review gate was started separately, about 4.5 hours before automatic re-review of rebases began. The table cell now reads "37 (36 automatic, 1 re-reviewed before automatic re-review began)". The bullet now begins "The first, in the first window, was on a rebase made by the queue, re-reviewed separately because automatic re-review of rebases began later that day. It was a liveness bug in scheduling code." No count or rate changed. (The one non-automatic gate of the 41 in the R2 entry above is this same gate.)

- Edit after the final check (coordinating seat, 2026-12-14 22:33 EST): check 4's only finding (N2) applied as the checker worded it. The post now says lens choice for agent-started rebases was "chosen case by case; usually all three" instead of "always got all three lenses", and the N1 line above now says 4 of 5 got all three. No numbers changed.
