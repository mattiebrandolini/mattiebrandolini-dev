---
title: "Resume the reviewer that found the bug, or start a fresh one?"
date: 2026-12-15
summary: "Resuming the QA session that found a bug to check its fix would cost more than a fresh session, not less, unless it skips re-reading the new code. Showing it catches nearly as much would take about 1,130 fix rounds per arm."
tags: ["code-review", "agents", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
updated:
  - date: 2026-12-24
    note: "Cost figures are now given per eligible fix round and as shares of the fresh re-check cost, instead of dollars a week, and the weekly rate of rounds is no longer given, in line with how this site reports costs (as ratios, shares or per-piece list-price equivalents). Each converted figure is the earlier weekly figure divided by the window's eligible rounds per week. The comparisons and conclusions are unchanged. The panel's resolution notes below were edited the same way."
---

*Claude wrote this draft inside Coleoid from the sources listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

An automated reviewer finds a bug, the author pushes a fix, and something has to check the fix. You can start a new reviewer session from nothing, or you can resume the session that found the bug. The resumed session already holds the code and the finding, so it looks like the cheaper option. Coleoid's QA was measured on this over about two weeks, and the decision that followed was not to run an A/B test. These are the numbers behind that decision.

The answer depends on things that vary between setups: how a provider prices cached context, how a review is split up, and how soon fixes come back. So it has to be measured locally, and this is one local measurement.

## The setup

Coleoid's QA reviews each change through three lenses, each in its own session. The confirmatory lens checks that the change does what it claims. The adversarial lens tries to break it. The module-interface lens checks how it fits the code around it. When a review fails, the work goes back for a fix, and the fix round includes a fresh confirmatory check at the new commit. The proposal was to resume the finder, the session that raised the problem, and have it do that confirmatory check instead. The idea was put up for testing on 8 December 2026, and the decision record that closed it carries the same date.

Two terms come up below. A session's *boot* is its first turn, where its starting context is written into the prompt cache. Its *orientation* is the work it does after that and before it first runs the tests: reading the brief, the diff and the surrounding code.

## Where the data came from

- Every fix round from 24 November to 9 December 2026 (2.16 weeks): 292 rounds.
- 258 of those had transcripts for both sessions. In 170 of the 258, the finder had ended 0 to 60 minutes before the re-check started, inside the one-hour lifetime of the prompt cache. Those 170 are the eligible rounds. Of the other 88, 83 came back after the hour and in 5 the re-check started before the finder had ended. The 34 without both transcripts were left out of all cost work.
- The feasibility check ran against copies of all 170 finder sessions, not the live ones.
- The cost of the current practice, fresh confirmatory sessions on the eligible rounds, was measured. The cost of the warm variant was estimated, because nothing routes fix rounds to resumed sessions yet, so there were no warm rounds to measure.
- All dollar figures are list-price equivalents computed from logged token counts, not amounts billed.

## The numbers

| Question | Result | Basis |
|---|---|---|
| Fix rounds, 24 Nov to 9 Dec | 292 | measured |
| Fix rounds whose re-check started within 1 hour of the last finder session ending | 73% (median 38.8 minutes) | measured |
| Eligible rounds (both transcripts, finder ended 0–60 minutes before the re-check) | 170 of 258 | measured |
| Eligible finder sessions refused by a resume check | 0 of 170 | executed on copies; checks only, no session resumed |
| Positive control: the same copies marked as finished, refused | 170 of 170 | executed on copies |
| Fresh confirmatory sessions on eligible rounds, mean per round | about $2.16 | measured |
| Boot cost a warm resume avoids, per round | about $0.23 (median) | estimated |
| Extra cache reads from carrying the finder's context, per round | about $0.49 (median) | estimated |
| Warm minus fresh, re-check kept whole, perfect cache hits, mean per round | $0.29–0.46 more ($0.34 with an 8k-token brief), 14–21% of the fresh cost | estimated |
| The same on today's resume path, which misses the cache | $1.30–1.46 more, 60–68% of the fresh cost | estimated |
| Warm minus fresh, all re-orientation skipped, perfect cache hits, mean per round | $0.08–0.24 less ($0.19 with an 8k-token brief), 4–11% of the fresh cost | estimated |
| Eligible rounds whose finder was an adversarial or module-interface session | 78 of 170 | counted |
| Rounds per arm to show the catch rate is no more than 5 points lower | about 1,130 | estimated |
| Weeks that would take at the window's rate of eligible rounds | about 29 | estimated |

## What follows from them

Timing passes. The prompt cache lasts an hour, and in 73% of fix rounds the re-check started inside that hour. The median gap was 38.8 minutes, 41% came within 30 minutes, and 27% came after the hour. Being inside the hour is necessary for a cache hit but does not guarantee one.

Feasibility is narrower than "it works". The test ran the real resume refusal checks of both resume paths on copies of the 170 finder sessions, and none refused. As a positive control, the same copies were altered so the checks would see each session as finished, and every check refused all 170, so the test could detect a refusal. Nothing was actually resumed, and the test does not show that it would work end to end. One launch path would start the resumed session in a new directory, where it would not find the conversation. The other would find it, but its tool list differs from the QA launch, so the cached prefix would miss. The second path's check was also run with two of its arms stubbed out. Both only hold or queue work in special windows. And no dispatcher, the code that routes work to sessions, sends a fix round to a resumed session, so building this would be real work.

The money goes the wrong way. A resumed session saves the boot, a median of about $0.23 per round. It then carries the finder's context, a median of about 125k tokens, through about 30 turns of reviewing. Compared with a fresh session, which starts at about 50k tokens, that is about 83k extra tokens per turn once an 8k-token resume brief is added. At $0.20 per million cached tokens read, that comes to about $0.49 per round. The warm-minus-fresh figures in the table are means of each eligible round's own estimate, not a difference of the two medians, which is why the 8k-brief figure is not exactly $0.49 − $0.23. If the warm session re-reads the fix as carefully as a fresh one would, it costs $0.29 to $0.46 a round more, 14% to 21% of what the fresh re-check costs, depending on the size of the resume brief. That range assumes perfect cache hits, which today's code does not provide. On today's resume path the estimate is $1.30 to $1.46 a round more.

A warm resume saves money only if it skips some of its re-orientation at the new commit. The cost model keeps every verification turn, including the test runs, and drops a share of the orientation turns. Skipping all of them saves $0.08 to $0.24 a round ($0.19 with an 8k-token brief), at most about 11% of what the fresh re-checks cost. For the median round, the warm session has to skip about 40% of its re-orientation before it saves anything. Two of the review passes on the report noted that its rule for where orientation ends also matches commands that only mention tests without running them. So orientation, and with it these savings, is somewhat undercounted. By the same rule, the fresh sessions' whole boot and orientation cost is about $0.66 a round, about 30% of the fresh re-check. That is the most a warm resume could save before paying for the extra cache reads, and it is understated for the same reason.

Skipping re-orientation means the session checks the new commit from what it remembers of the old one. That is the anchoring the confirmatory check is there to prevent, and the decision cites it as the reason to keep fresh checks. Nothing measured whether a warm session that skips re-orientation would actually miss more. But the version that saves money is the version that re-reads less of the code it is meant to confirm.

There is a second risk that has nothing to do with cost. In 78 of the 170 eligible rounds the finder was an adversarial or module-interface session. Resuming it as the confirmatory leg would hand the confirmatory check to a session that reviewed with a different lens. The decision lists that as a separate risk.

Then there is the test that was never run. The planned measure of catching is the share of re-checks that fail the fix at the new commit, currently 35% (60 of 170 eligible rounds). Missed problems would be tracked through two secondary signals: the confirmatory check passing while a fresh adversarial or module-interface check fails, and failures or reverts within seven days of landing. The design is a one-sided non-inferiority test. It would show that the warm arm's catch rate is no more than 5 points below the fresh arm's, not that the two are equal. With a 35% baseline, an assumed true difference of zero, a one-sided error rate of 5%, 80% power and a 50/50 split, that needs about 1,130 rounds per arm. At the rate of eligible rounds seen in the window, that is about 29 weeks. Limited to rounds where both sessions could share a prompt cache, which is the population the test would actually use, it is about 32 weeks. Limited to confirmatory finders, the case the lens risk argues for, it is about 53. That is a long time to run two arms side by side to defend a change that, on the estimate, costs more.

The report behind these numbers went through the same kind of fix round it was measuring. Its first version failed all three lenses because it claimed one resume check would refuse a finished session, and that was false. The fix round replaced the claim by running the real checks on the copies. It also corrected where the cost model draws the line between start-up and verification, and narrowed the test design to one hypothesis. Those corrections changed the headline figures: round 1 had put the boot saving at about $0.32 and the test at about 330 rounds per arm, over 8 weeks. The figures above are the corrected ones. The second version passed all three lenses. All three reviewers re-ran the feasibility check on copies and reproduced the cost figures with the lens kept whole. Two recomputed them independently and one re-ran the scripts to identical output. Two also checked the sample size. The model's assumptions were reviewed but not independently tested: no context compaction, and verification turns matching a fresh session's.

## What the data can't tell you

None of this measures whether a resumed reviewer catches more or fewer problems than a fresh one. That is the question the 1,130-round estimate is about, and it is still open. The warm-variant cost figures are estimates built from per-round costs, not costs from warm sessions running in production. The cost of today's resume path rests on reading the code, not on running it. The window is about two weeks of one system's fix rounds. The timing data stops at one hour: it does not show how late the 27% of rounds that came back after the hour ran, beyond a 72-hour cutoff for counting a round at all.

The decision says to revisit the idea if cached context gets much cheaper to read, or if fix rounds become a much larger share of QA spend. It gives no thresholds for either. If cache reads got cheap enough to flip the money, the anchoring and lens-crossing risks would still be there, and they would still need the catch-rate test that has not been run.

## Sources

- The decision record from 8 December 2026 that closed this question, and the measurement report it cites. Together they cover the fix-round timing over 24 November to 9 December, the resume feasibility check on copies of the eligible finder sessions with its positive control, the cost comparison against fresh confirmatory sessions, the lens-crossing count, the sample-size estimate for a catch-rate test, and the two review rounds the report went through. These records are internal and not published.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner, privacy and release reader; all Claude models), blind to one another.
Bucket: NO-GATE. The final text is a measurement write-up about an agent system's QA, with no first-person voice from Mattie and nothing about her personally. The privacy reader chose HER-YES because of three things, and all three are gone from the final text: a pair of figures that let a reader derive a total spend, a personal approval attribution, and wording that attributed the decision to her. The dollar figures that remain are labelled as list-price equivalents computed from token counts, not amounts billed. They cover only the re-check sessions being compared, and no total can be derived from them.

### Findings and resolutions

Every factual change was re-checked against the primary records before it was made: the decision record, the open thread it closed, the measurement report and its single saved run output, the three round-2 review verdicts, and the code history since 8 December.

| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Privacy | A dollar figure next to a share of total QA spend let a reader derive a total spend | MUST | FIXED: the share of total QA spend is removed from the summary, the table and the text. Savings are now given only against the cost of the fresh re-checks being compared (at most about 11%). |
| Privacy | Weekly dollar figures with no basis given; "measured" reads like a bill | SHOULD | FIXED: added a line saying all dollar figures are list-price equivalents computed from logged token counts, not amounts billed. The summary now gives the direction (costs more, not less) with no dollar figure. Since 24 December the figures are given per eligible round, not per week. |
| Privacy | "We ... decided" attributed the decision to Mattie | SHOULD | FIXED: now "the decision that followed was not to run an A/B test". The record shows the call was made as part of the measurement, not by her. |
| Privacy | A personal approval attribution | SHOULD | FIXED: removed. The post now says only that the idea was put up for testing on 8 December. |
| Privacy | "Neither has happened as of this draft" is unsupported | SHOULD | FIXED: sentence deleted (see Evidence F9). |
| Privacy | The fix-round paragraph praised the fix | NIT | FIXED: the evaluative clause is gone. The paragraph now states what was false and what replaced it. |
| Privacy | Internal jargon (boot, dispatcher, lens names) not explained | NIT | FIXED: boot and orientation are defined in the setup section, each lens gets a one-line description, and dispatcher is glossed where it first appears. |
| Evidence | F1: "accepted a resume" / "running the resume": nothing was resumed, only the refusal checks ran | MUST | FIXED: confirmed in the report header ("no real session resumed") and in the run output. The table row now reads "refused by a resume check: 0 of 170 (checks only, no session resumed)". The fix-round paragraph says the real checks were run. |
| Evidence | F2: "feasibility passes" / "no part of the stack refused" hides that one path would not find the conversation and the other would miss the cache, and that two guard arms were stubbed | MUST | FIXED: confirmed in the run output (new directory 170/170) and in the report's feasibility answer. The stubbed arms are confirmed in a round-2 verdict. The feasibility paragraph now states all three limits and says nothing was resumed end to end. |
| Evidence | F3: "170 of those" used the 292 rounds as the denominator; the record uses 258 | MUST | FIXED: confirmed in the run output ("170 of 258"; "258 of 292" with both transcripts). The post now accounts for 292 → 258 → 170. |
| Evidence | F4: the draft's "most it could save" figure (about $0.24 a round) is one model cell, the reviewers recorded it as undercounted, and the real ceiling is about $0.66 a round | MUST | FIXED: confirmed in the run output's grid, in the report (boot about $0.34 plus orientation about $0.32 a round, both means) and in two round-2 verdicts (the orientation rule matches commands that only mention tests). The post now gives $0.08–0.24 a round ($0.19 at an 8k brief), says it is undercounted, and gives the boot-plus-orientation figure, which shares the undercount. |
| Evidence | F5: the 8k-brief figure assumes perfect cache hits; on today's path the extra cost is several times larger | SHOULD | FIXED: confirmed in the run output grid. The post now gives $0.29–0.46 a round under perfect hits and $1.30–1.46 a round on today's path, and says the latter rests on a code read. |
| Evidence | F6: 29 weeks uses a broader population than the test would use; "catch rate" is undefined | SHOULD | FIXED: recomputed from the run output (151 of 170 could share a cache, giving about 32 weeks; 92 confirmatory finders, giving about 53 weeks). Both match a round-2 verdict. Catch rate is now defined as the share of re-checks that fail the fix (35%). |
| Evidence | F7: dollars are list-price equivalents, not cash | SHOULD | FIXED: confirmed in the report's caveats. A basis line was added in generic terms. |
| Evidence | F8: the fix round also changed the headline numbers | SHOULD | FIXED: confirmed in the open thread's round-1 note (about $0.32 boot, about 330 rounds per arm, 8+ weeks). The post now says what was corrected and gives the round-1 figures. |
| Evidence | F9: "Neither has happened as of this draft" is unchecked | SHOULD | FIXED: deleted. There is no re-measurement in the records or in the code history since 8 December. |
| Evidence | F10: the timing caveat says the record has no distribution, but it does | SHOULD | FIXED: confirmed in the run output (median 38.8 minutes; 9%, 41% and 73% within 5, 30 and 60 minutes). The post gives these figures, and the caveat now names the real gap: how late the rounds after the hour ran. |
| Evidence | F11: "re-checked" means the re-check started | NIT | FIXED: the table row and the text now say "started". |
| Evidence | F12: the two headline figures come from different brief sizes | NIT | FIXED: both are now given as ranges, with the 8k-brief value of each ($0.34 and $0.19 a round). |
| Evidence | F13: "the same day" depends on the time zone | NIT | FIXED in part: the sentence now ties the date to the decision record's own date field. DECLINED adding a time zone: the post does not need it, and the privacy rules keep it out. |
| Practitioner | F1: the headline cost difference does not follow from the published inputs (two weeks, $0.49 − $0.23) | MUST | FIXED: checked against the run output. The window is 2.16 weeks, the $0.49 and $0.23 are medians, and the cost difference is built from each round's own estimate. The post now says so (since 24 December as a mean per eligible round). |
| Practitioner | F2: the cache charge needs a unit and a rate | SHOULD | FIXED: the post now gives the per-turn extra (about 83k tokens: about 125k finder context plus an 8k brief, minus the 50k a fresh session starts with) and the list rate of $0.20 per million cached tokens read. Recomputed: 30 × 83,413 × $0.20/M ≈ $0.50, which matches the record's $0.49. |
| Practitioner | F3: anchoring is a proposed risk, not an observed loss | MUST | FIXED: the post now names what the cheaper model skips (orientation turns) and keeps (every verification turn), gives the median break-even (skipping about 40%), calls anchoring the risk the decision cites, and says its effect on detection was not measured. |
| Practitioner | F4: the saving figure has no auditable baseline (gross or net?) | SHOULD | FIXED: the table now gives warm minus fresh for each scenario, all net against the measured fresh cost. The share of total QA spend was removed for privacy (see the first row). The reviewer's arithmetic mixed two brief sizes; at one brief size the figures are consistent. |
| Practitioner | F5: the table called historical rounds "warm rounds" | MUST | FIXED: the row now reads "Eligible rounds whose finder was an adversarial or module-interface session". |
| Practitioner | F6: a result on copies was reported as stack-wide | MUST | FIXED: the post now names what was tested (the refusal checks of both resume paths), the success signal (no check refuses), the control (copies altered to look finished, all refused) and what is untested (an end-to-end resume and dispatch). |
| Practitioner | F7: timing and eligibility use different populations; no criterion for "an hour" | SHOULD | FIXED: eligibility is defined, the excluded 34 and 88 rounds are accounted for, the criterion is given (the prompt cache's one-hour lifetime, confirmed in the run output), and the post notes that being inside the hour does not guarantee a cache hit. |
| Practitioner | F8: the headline says "as much" but the test bounds a one-sided loss | MUST | FIXED: the summary now says "nearly as much", and the text gives the endpoint, the secondary signals for missed problems, the one-sided non-inferiority design, the margin, baseline, error rate, power, split and assumed true difference. Recomputed: n ≈ 1,130 per arm. |
| Practitioner | F9: 29 weeks does not follow from the stated round rate | SHOULD | FIXED: the rate is 170 eligible rounds over 2.16 weeks. 2 × 1,130 rounds at that rate is about 28.7 weeks, which matches the record. |
| Practitioner | F10: "Neither has happened" has no dated observation; the triggers are vague | MUST | FIXED: sentence deleted. The post now says the decision gives no thresholds. |
| Practitioner | F11: readers cannot tell what the reviewers reproduced | SHOULD | FIXED: the post now says which reviewers re-ran the feasibility check, which reproduced the cost figures and how, that two checked the sample size, and which assumptions were reviewed but not tested. The sources line says the records are internal and not published. |

### Open questions

- Whether a resumed reviewer catches fewer problems than a fresh one is unmeasured, and the post says so.
- The orientation undercount noted by two reviewers was not re-measured, so the true no-re-orientation saving is somewhat above the model's figure, and the boot-plus-orientation figure is understated in the same way.
- The underlying records are not published, so a reader cannot check the figures independently. The post lists what was reproduced and by whom instead.
- Whether to show weekly dollar figures for the system at all was a release choice. They were kept at first, labelled as list-price equivalents; since 24 December the post gives costs per eligible round and as shares instead.

### Edits after the final check

- Fix 1, the boot-plus-orientation "hard ceiling": the checker found that the figure is boot plus orientation measured with the same orientation rule the review passes found ends orientation too early, so it is also an undercount, not a hard bound. Re-checked against the report's phase figures and the module-interface review pass, which says the orientation phase itself is understated. The post's sentence now uses the checker's wording: that figure is the most a warm resume could save before paying for the extra cache reads, and it is understated for the same reason. In this note, the Evidence F4 row now says the post gives the boot-plus-orientation figure, which shares the undercount, and the open question now says the true saving is somewhat above the model's figure and the boot-plus-orientation figure is understated in the same way.
- Fix 2, "the other 88 came back too late": the checker found that only 83 of the 88 came back after the hour, and in 5 the re-check started before the finder had ended. Re-checked against the saved per-round gaps: 170 within the hour, 83 over it, 5 negative. The sentence now uses the checker's wording, and the clause about the 34 rounds without both transcripts became its own sentence.
