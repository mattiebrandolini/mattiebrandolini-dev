---
title: "A 'fastest cores' pin that picked 2 of 24 CPUs"
date: 2026-12-16
summary: "A guard-latency test that took about 0.6 s on its own hit a 10 s wall-clock cut in a parallel suite at moderate load. The record traced it to a CPU-pinning helper that chose cores by exact match on reported maximum frequency, which on a hybrid chip put every concurrent measurement on 2 of 24 CPUs."
tags: ["testing", "cpu-affinity", "hybrid-cpu", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel and revised after it. Mattie has not reviewed it.*

On 21 November 2026, a full test-suite run in Coleoid came back with one red test. It was a latency test for one of Coleoid's guards. The test checks two things about a single guard decision. It holds the decision's CPU time to a bound, and, separately, it stops any decision that runs past 10 seconds of wall-clock time. That 10 s cut wraps only the guard call, and it exists to stop a hang from freezing the suite. The decision in this test takes about 0.6 s when the test runs alone. In the suite, with the machine's load average around 20, it ran into the 10 s wall-clock cut. Rerun in isolation, it passed three times out of three.

Because the cut stopped it, the true duration is unknown. It was more than 10 s, which is more than 16 times its standalone time, at a load of about 20.

## What it looked like

It looked like load. These latency tests had a history of exactly that.

Earlier that day, the same family of tests had been turning other work streams' full suite runs red. One failed at a load of about 60. Five failed together in a merge-queue run at a load of about 70; those five measured 1.01 to 1.03 s of CPU time against a strict 1.0 s CPU bound. The guard's decisions were unchanged every time, and every one of those tests passed in isolation. Because these tests run in every suite in the system, each of those reds cost the affected work stream a rerun of about 30 minutes or a false bounce.

So the work queue was reordered to fix the measuring stick first. The change made each CPU-time bound relative to a calibration loop run in the same process, right after the decision being measured. The aim was that machine-wide load would slow both by a similar factor and cancel out. That is a design aim, not a guarantee: measurements recorded with the change showed the calibration slowing somewhat faster than the guard under load. The guard's own decisions and its fail-closed budget tests stayed exactly as they were. The rule that any real loosening of the guard's latency stays blocking was not touched. That change was in the stack under test when this red appeared.

A latency test, red under load, green alone, in the middle of a change to make latency tests tolerate load: the obvious reading is "more of the same, rerun it". The tracking notes reached the opposite conclusion and treated it as a defect to find, not a load failure to rerun past.

## Why the record did not accept load as the answer

The two kinds of red are not directly comparable. The earlier five were CPU-time readings a few percent over a 1.0 s CPU bound. This one was a wall-clock reading. Time a process spends ready to run but waiting for a CPU adds to its wall-clock time and adds nothing to its CPU time, so ordinary contention can stretch wall time much more than CPU time. A load average is also a machine-wide figure; it says nothing about how many processes were queued on the particular cores this decision could use.

What the size of the miss did do was prompt a look at where the measurement was allowed to run. A wall-clock stall of more than 16 times standalone, at a load of about 20, was out of scale with the earlier reds at loads of 60 to 70. The tracking notes record that as the reason the red was not rerun. The evidence that settled the cause came afterwards, from runs that changed only the CPU pin (below).

## The mechanism

The calibration change pinned every latency measurement, and its calibration loop, to the machine's fast cores. It reused an existing test helper for that. The helper's docstring said it pinned to the machine's 8 performance cores.

The machine is an Intel Core Ultra 9 285K: 24 CPUs, of which 8 are performance cores. The helper read each CPU's reported maximum frequency from the kernel. On this machine those values are:

| Reported maximum frequency | CPUs | Core type (kernel's own map) |
|---|---|---|
| 5.8 GHz | 2 | performance |
| 5.6 GHz | 6 | performance |
| 4.6 GHz | 16 | efficiency |

The helper kept only the CPUs whose reported maximum equalled the highest value on the machine. On this chip that is not the 8 performance cores. It is the 2 at 5.8 GHz.

On its own that would only have made the pin narrower than documented. What turned it into a pile-up was the calibration change routing every latency test, and every calibration loop, through the helper. The suite runs tests in parallel processes, so concurrent measurements from different processes were all confined to the same 2 CPUs out of 24. The tracking notes give that as the cause: the decision that takes 0.6 s on a quiet core was waiting behind other measurements for those two cores. A CPU-time bound relative to calibration does nothing about the separate 10 s wall-clock cut, which is fixed.

## The fix

The fix was test-only. The new pin keeps every CPU whose reported maximum frequency is at least 0.9 of the highest. That is a frequency threshold, not a lookup of core type. On this chip the cut falls at 5.22 GHz, between 5.6 and 4.6, and it selects CPUs 0 to 7, which are the same 8 CPUs the kernel lists as performance cores.

The fix carries four new tests: the 285K's frequency table gives the 8 performance cores; a non-hybrid table gives every CPU; an unreadable table gives no pin; and a measurement pins to the 8 and then restores the original affinity. The 0.9 fraction is a named setting, and the commit records that setting it to 1.0, which reproduces the old equality rule, turns two of the tests red. By reading the tests, those are the 285K-table test (it expects 8 CPUs and would get 2) and the pin-and-restore test (it expects the pin to be the 8).

After the fix, the latency test files and the tests for the rest of the stack were run with 8 parallel processes at a load of about 40, twice the load of the original failure. 1,755 tests passed. The record gives only that total, not per-case timings.

The stronger evidence came from review passes that ran the latency tests with 8 parallel processes under heavy outside load, once on the old two-core pin and once on the fixed pin:

| Pin | Load | 10 s wall-clock cuts hit |
|---|---|---|
| old (2 CPUs) | about 87 | 7 |
| fixed (8 CPUs) | about 95, then two more runs | 1, then 0 and 0 |
| old (2 CPUs), adversarial run | about 85 | 6 |
| fixed (8 CPUs), adversarial run | up to about 100 | 0 (73 of 73 passed; slowest 7.64 s) |

A third pass found the fixed pin's slowest wall-clock times were 40 to 60 percent of the old pin's at loads of 45 to 57. The review concluded that the pile-up was the main cause. These runs were under outside load the reviewers did not control, so they compare the two pins at similar loads, not under an identical workload.

## What the fix did not end

The pin fix did not end every latency red. The next full-suite run with the fix, at a load of about 60, hit the 10 s wall-clock cut once more. Full runs at moderate load (about 18 to 35) also failed in a different way, two out of two by the record's count: under contention the guard's own fail-closed CPU budget ran out and it correctly refused a benign command, which the test read as a changed decision. A follow-up test-only change the same day moved the hang cut onto CPU time with a separate wall-clock backstop, and made the tests treat a refusal for budget reasons as inconclusive and retry it, while any other refusal stays a hard failure.

## How to check for this

- If a helper picks "the fastest cores", count what it actually returns on the machine you run on, and compare that with what its docstring says. On a hybrid chip with favoured cores, an exact match on maximum frequency can return far fewer CPUs than the core type.
- If you need a particular core type, check membership against the kernel's core-type map where one exists, not only a frequency value. A frequency threshold is a heuristic: it works where the core types are well separated in frequency and can misplace cores where they are not.
- Know which clock each limit reads. A CPU-time bound and a wall-clock cut respond to contention differently, so their misses are not comparable.
- When a wall-clock miss is far out of scale with what load has done before, check where the work is allowed to run before rerunning. Then confirm the cause by changing only that and comparing timeout counts at similar load.

## What is still open

The same day, the other test suite that used the original helper switched to the 0.9 rule. Later that day it was changed to call the same shared function as this fix, so both suites now use one definition of the rule.

Two days later a test was added at the 0.9 cut-off's edge: a CPU exactly at 0.9 of the top frequency is in the class, and one just below it is out. The fraction itself was checked on only one real chip, where it separates the 8 performance cores from the rest. Nothing in the record tests it on a hybrid part whose core types sit closer together in maximum frequency, and there it could pull in cores the pin was meant to exclude.

## Sources

- The tracking notes from that day that reordered the work queue, with the load figures for the earlier latency-test failures and the plan for calibration-relative bounds.
- The tracking notes recording the start of the calibration change, with its specification and the checks it was required to pass.
- The tracking notes recording the failure, the identified cause, the fix, its mutation check and the verification run.
- The fix commit and its four tests.
- The later commit that added a test at the 0.9 cut-off's edge.
- The review notes with the before-and-after wall-clock cut counts under heavy load, and the notes on the later full-suite reds.
- The record of the follow-up change that moved the hang cut onto CPU time and retried budget refusals.
- The tracking notes recording the other suite's switch to the 0.9 rule and the later move to one shared rule.
- The end-of-day lessons written by the session that did the work, which restate the cause and the fix.
- The kernel's reported maximum frequency and core-type map on the machine, read at revision time.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner and skeptic, privacy and release reader; model families not stated in the reports), blind to one another.
Bucket: NO-GATE. The post describes a test-infrastructure defect (a CPU-pinning test helper) and its test-only fix, not an open security hole: no code-execution path, credential, cross-project access or guard bypass, and the guard's decisions were unchanged. It is labelled as Claude-written, is not in Mattie's first-person voice, and says nothing about her personally once one small home-setup detail was removed.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | "Still open" said the other suite still used the two-core helper; it was fixed the same day | MUST | FIXED: re-checked the tracking notes and the git history of the other suite's test file; both follow-up changes landed on 21 November. The section now says the other suite switched to the 0.9 rule that day and later to the same shared function. |
| Evidence | The load argument compared a CPU-time overage with a wall-clock stall, and stated a general rule not in the record | MUST | FIXED: the section is rewritten to say which clock each figure reads and why they are not comparable. The size of the miss is now presented as what prompted a look at the CPU pin, and the before-and-after review runs are given as the evidence for the cause. |
| Evidence | The post omitted that full-suite runs with the fix were still red | SHOULD | FIXED: new section "What the fix did not end" gives the later wall-clock cut at load about 60 and the budget refusals at moderate load, and the follow-up change that addressed both (confirmed in the record and in git history). |
| Evidence | "1 to 3 percent" was applied to the load-60 red, which has no recorded margin | SHOULD | FIXED: the margin is now attributed only to the five reds at load about 70. |
| Evidence | The post never said the main bound is CPU time | SHOULD | FIXED: the opening now names both the CPU-time bound and the separate 10 s wall-clock cut. |
| Evidence | "About 16 times" and "at least 16 times" were inconsistent | NIT | FIXED: now "more than 16 times", with a note that the true duration is unknown because the cut stopped it. |
| Evidence | The untested 0.9 boundary was not mentioned | NIT | FIXED (by the record, not the post): the reviser first added it as open, but the edge test landed on 23 November. The post now says so. |
| Evidence | Sources omitted the fix commit, review data and the other suite's changes | NIT | FIXED: sources added for each. |
| Practitioner | Two misses use different clocks and baselines; the causal rule should go from the body and checklist | MUST | FIXED: as for the evidence reviewer's matching finding. The checklist item is replaced by two: know which clock each limit reads, and check where work may run, then confirm by changing only that. |
| Practitioner | A two-CPU mask does not by itself show why this decision timed out | MUST | FIXED: the cause is now attributed to the tracking notes, and the post adds the review runs that changed only the pin at similar load (old pin 7 and 6 cuts, fixed pin 1 then 0, and 73 of 73), with the caveat that outside load was not controlled. |
| Practitioner | Same-process calibration does not guarantee cancellation | MUST | FIXED: cancellation is now described as the design aim, and the post cites recorded measurements showing the calibration slowing faster than the guard under load. |
| Practitioner | The 1 to 3 percent figure was attributed to too many failures | MUST | FIXED: as for the evidence reviewer's matching finding. |
| Practitioner | The 0.9 cut-off is a frequency threshold, not a core-type selector | MUST | FIXED: the fix section and checklist now call it a frequency threshold. The selected CPUs were checked against the kernel's own core-type map on the machine (performance cores 0 to 7, efficiency 8 to 23), and the post says so. |
| Practitioner | The deadline crossing is only a lower bound; timer scope matters | SHOULD | FIXED: the post says the 10 s cut wraps only the guard call (checked in the test file at the stack under test) and that the true duration is unknown. |
| Practitioner | The mutation check and passing run leave different questions open | SHOULD | FIXED: the four new tests are described, and the two that go red at 1.0 are named with expected and observed results (identified by reading the tests, as the commit gives only the count). The 1,755 figure is marked as an aggregate with no per-case timings in the record. |
| Practitioner | Incident figures have no inspectable record; 5.8 GHz may be a reported value | SHOULD | FIXED: added a table of reported maximum frequency, CPU count and kernel core type, re-read on the machine, and the text now says "reported maximum frequency". A run table with before-and-after counts is added from the review notes. |
| Privacy | Present-tense claim that another suite is still unfixed; "owners" implies other people | SHOULD | FIXED: the claim was wrong (see the evidence reviewer's first finding) and is replaced; "owners" is gone. |
| Privacy | "cost someone" implies human staff | NIT | FIXED: now "cost the affected work stream". |
| Privacy | A home-infrastructure detail not needed for the mechanism | NIT | FIXED: removed. |
| Privacy | "Earlier the same morning" is not dated by the record | NIT | FIXED: now "Earlier that day", which the record supports. |

### Open questions
- Whether the 0.9 threshold holds on other hybrid chips is untested; the post says so.
- The review runs that compare the two pins ran under outside load that was not controlled, so they show the pile-up was the main cause but are not a matched experiment. The post says so.
- That two specific tests go red at a fraction of 1.0 is read from the test code; the commit records the count, and this revision did not re-run it.

### Edits after the final check
- The final check found that "What is still open" called the 0.9 cut-off's edge untested, but a test at that edge was added on 23 November and is in the current code (re-checked in the git history and the test file). The post's sentence now uses the checker's wording: two days later a test was added at the edge, a CPU exactly at 0.9 of the top frequency is in the class and one just below it is out, and the fraction itself was checked on only one real chip; the rest of that paragraph is unchanged. A source bullet for that later commit is added. The evidence reviewer's 0.9-boundary row now reads as fixed by the record, not the post, with the 23 November date (the checker's wording carried an internal work-item label, left out here). The first open question now says only that the threshold is untested on other hybrid chips.
