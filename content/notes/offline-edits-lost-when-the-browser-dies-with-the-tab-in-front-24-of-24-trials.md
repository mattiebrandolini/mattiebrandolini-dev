---
title: "Offline edits lost when the browser dies with the tab in front: 24 of 24 trials, and none when the tab was hidden first"
date: 2026-12-18
summary: "A character-sheet app kept unsaved edits only when the tab was hidden or the page was left. With its server unreachable and the tab still in front, a killed browser lost every edit in all 24 trials (36 typed field edits), while three control cases kept every edit in all 60 of theirs."
tags: ["browser", "localstorage", "offline", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel and revised after it. Mattie has not reviewed it.*

A player is at a table with no Wi-Fi. They keep editing their character sheet in the browser. Every save fails and the app keeps retrying. The tab never leaves the front of the screen. Then the browser dies. When the sheet is opened again, are those edits still there?

The app is one this project builds. The cases below were scripted against a development build. They were not reported by players. We simulated one abrupt ending: killing Chromium while the sheet was in front and its server refused every connection. In all 24 trials the pending edits were lost. Three control cases, each changing the conditions around the kill, lost nothing. A battery running out, a power cut or an operating-system shutdown was not tested.

## What the app did at the time of the measurement

The sheet saves to a server through an autosaver. When a save fails, the autosaver retries every 3 seconds and shows "Save failed - retrying" each time. The unsaved state is also written to `localStorage`, so that a lost edit can be restored the next time the sheet is opened. In the version measured, that write happened at two moments only: at `pagehide`, and when the tab became hidden (`visibilitychange` to `hidden`).

The second of those moments was added shortly before this measurement. An earlier measurement had found that an edit pending or already failing when the tab was hidden, followed by a kill of the browser with no `pagehide`, was lost 18 of 18 times, on each of two variants of that case. A normal `pagehide` leave kept the edit 18 of 18. The fix was to keep the edit at the hide too. Its design notes named, among the cases it did not cover, a crash while the tab is still in front. The earlier run had included that case only as a 2-second control (lost 18 of 18). This measurement holds the tab in front through 12 seconds of failing retries and adds three control cases.

## How it was measured

- Headed Chromium (Chrome for Testing 159, Linux) on a virtual display, driven over the Chrome DevTools Protocol, against the app's real server.
- "No network" means the server process was stopped, so every request got an immediate connection refusal. The server was started again (same port, same data) after the kill and before the result was read.
- Each trial used a fresh browser in its own profile. The kill was a `SIGKILL` to the browser's whole process group, which fires neither `visibilitychange` nor `pagehide`. The operating system kept running.
- The edits were made on four targets: the name field, the notes field, the first tracking number, and all three of those typed 2 seconds apart, standing in for a stretch of play. Each field was clicked and typed with real mouse and key events.
- The same cases ran on all six game systems (rule sets) the app supports, each with its own sheet layout. Every one gave the same result.
- Readback: after the kill, the same profile was reopened, first on a page of the app's origin that does not load the sheet. There the number of kept edits in `localStorage` was counted, before the app could take anything back. Then the sheet was opened, and after 4 seconds the browser was closed and the server's record was read. A trial counts as kept only if every typed value is in that record.

## The numbers

84 trials: one per game system, target and case, none of them lost to a harness fault.

| Case | Network | Before the kill | Targets | Trials | Trials with every edit kept |
|---|---|---|---|---|---|
| In front, failing | down | type, then 12 s with the tab in front while saves fail and retry | all four | 24 | 0 |
| Hidden first | down | type, 2 s, another tab brought to the front, 10 s | single fields only | 18 | 18 |
| Network up | up | type, 3 s with the tab in front | single fields only | 18 | 18 |
| Network back | down, then up | type, 2 s, server started again, 6 s with the tab in front | all four | 24 | 24 |

Hidden first and network up used the three single-field targets only (3 targets x 6 systems = 18). The waits are counted from the end of typing. Counted as field edits, the losing case lost 36 and the three control cases kept 72.

The losing case, by target:

| Target | Trials | Lost |
|---|---|---|
| Name | 6 | 6 |
| Notes | 6 | 6 |
| First tracking number | 6 | 6 |
| All three fields | 6 | 6, with 0 of 3 fields saved in each |

That is 36 typed field edits lost. In each of the 24 losing trials, the tab reported `visible` after typing, and just before the kill the sheet read "Save failed - retrying". At the reopen, no kept edit was found in `localStorage`, the sheet read "All changes saved", and the server's record held none of the typed values. In the "network back" case, where the retry lands before the kill, the all-fields trials saved 3 of 3 every time.

## What follows from them

Among the single-field edits, which all four cases share, the loss happened only when both conditions held: the save never reached the server, and the tab was never hidden. When the tab was hidden first, or the server came back while the tab was in front, the edit survived every time. The controls also differ in timing: the network-up case waited 3 seconds and the network-back case 8, against 12 in the losing case.

The cause, traced in the code, matches. The autosaver reports each failed save, but in the version measured nothing wrote the failing edit to `localStorage` while the page stayed visible. A browser that dies while visible fires neither of the two events the keep was attached to.

Chrome's [Page Lifecycle guidance](https://developer.chrome.com/docs/web-platform/page-lifecycle-api) treats the change to hidden as the last state change a page can reliably observe. MDN's [reference for the `visibilitychange` event](https://developer.mozilla.org/docs/Web/API/Document/visibilitychange_event) makes the same point. The app's hide keep sits at that moment, though it was added because of the earlier measurement. A tab that is never hidden never reaches that moment.

What is at risk is every edit typed since the saves started failing. That is the mechanism, not a measurement: only one wait was run, 12 seconds with the tab in front after the last keystroke (the outage itself ran from before the typing until after the kill). The data shows the loss but not how it changes with the length of the outage or the amount typed.

## What the data can't tell you

- Chromium only. Other browsers were not driven.
- A browser process kill, not a power loss. The operating system and its disk cache kept running. A battery that runs out, a suspend or a shutdown was not tested.
- The outage was a refused connection, which fails at once. A request that hangs was not tested.
- In the earlier measurement, a kill 1.5 seconds after a `pagehide` keep found nothing stored (3 of 3 trials) and a kill 10 seconds after found it (1 trial), all on one game system. That is consistent with Chrome committing `localStorage` to disk some seconds after the write, but the commit itself was not observed, and the timing of a keep made while the tab is in front was not measured.
- An edit still inside the autosaver's 600 ms debounce at the moment of the kill was not driven.
- The character builder keeps its drafts in `sessionStorage`, not `localStorage`, and was not part of this run.

## What changed after

Shortly after this measurement, a change was merged into the app's development version. It has not been deployed. While the tab is in front and a save is failing, it writes the unsaved state to `localStorage` once a second, and removes that copy once the save stops failing. Its tests froze the page 1.5 seconds after a failed save and found the edit restored, but a freeze is not a kill. Whether an edit survives a kill in the first seconds after that write, given the timing above, has not been measured.

## Sources

- The record of this measurement: the setup, the four cases, the per-target results, the traced cause in the sheet's code, and the stated limits.
- The design record for the earlier change that keeps a sheet's unsaved edits when the tab is hidden, including the measurement that motivated it, its `localStorage` timing trial, and the limits it left open.
- The design and merge records for the later change that keeps a failing edit while the tab is in front.
- Chrome's Page Lifecycle API documentation and MDN's reference for the `visibilitychange` event, both linked above.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor and privacy and release reader on Claude; outside practitioner and skeptic on an OpenAI Codex model), blind to one another.
Bucket: NO-GATE. The post is a measurement of a browser storage behaviour in an app this project builds, labelled as Claude-written, not in Mattie's voice and about nothing of hers personally. The defect is the loss of a user's own unsaved edits when the browser dies. It is not a security hole: no code-execution path, no exposed credential, no access to another project's or user's data, no guard bypass. A change addressing it has also since been merged into the development version. No privacy removals were needed.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | A fix for the measured case was merged before publication; "the fix is still open" and "two moments only" are stale | MUST | FIXED: re-checked the design and merge records (merged into the development version, no deploy record found). Section renamed "at the time of the measurement", "in the version measured" added, and a new "What changed after" section says what was merged, that it is not deployed, that its test froze the page rather than killing it, and that a kill soon after its write is unmeasured. |
| Evidence | Summary and table count trials as "edits" | MUST | FIXED: re-counted the run log (24 losing trials, 36 field edits lost; 60 control trials, 72 field edits kept). Summary, title and column now say trials, with field-edit counts stated. |
| Evidence | The outage was not "12 seconds" | MUST | FIXED: harness confirms the server stopped before typing and restarted after the kill. Text now says the single fixed wait was 12 s after the last keystroke, and the outage ran from before typing until after the kill. |
| Evidence | Two control cases never ran the all-fields target | SHOULD | FIXED: confirmed in the harness and log (no all-fields rows for those two cases). Table gains a Targets column and a line explaining 18 = 3 x 6; the conclusion is scoped to the shared single-field edits. |
| Evidence | One trial per combination not stated | SHOULD | FIXED: confirmed the runner uses one repeat. Now "one per game system, target and case". |
| Evidence | All fields, not only the tracking number, were typed with real key events | SHOULD | FIXED: confirmed in the harness. Now says each field was clicked and typed with real mouse and key events. |
| Evidence | Earlier design record listed more than one uncovered case, and the earlier run had a short version of this case | SHOULD | FIXED: confirmed in the earlier design and measurement records (2-second control, lost 18 of 18). Text now says "among the cases it did not cover" and names the earlier 2-second control. |
| Evidence | "which is why the app keeps its edits there" is unsupported | SHOULD | FIXED: the design record gives the earlier measurement as the reason. Text now says the hide keep sits at that moment but was added because of the earlier measurement. |
| Evidence | localStorage timing rests on four trials on one system; disk commit is inferred | SHOULD | FIXED: re-read both timing logs (3 trials at 1.5 s, 1 at 10 s, one game system). Now reported as observations, "consistent with" a delayed commit that was not observed. |
| Evidence | "Systems" not explained | SHOULD | FIXED: now "six game systems (rule sets) the app supports, each with its own sheet layout". |
| Evidence | Visibility was read after typing, not just before the kill | NIT | FIXED: confirmed in the harness. Sentence reordered: visible after typing, status just before the kill. |
| Evidence | Displayed old values not read in this run | NIT | FIXED: now says the server's record held none of the typed values. |
| Evidence | "This is the gap left by the common advice" frames significance | NIT | FIXED: sentence removed. |
| Practitioner | Summary counts trials as edits | MUST | FIXED: same change as the evidence finding on units, including "trials" in the title. |
| Practitioner | Opening answers a power-loss question with a process-kill result | MUST | FIXED: battery removed from the opening scene; the second paragraph says one abrupt ending (a process kill) was simulated and battery or power loss was not tested; a matching limit was added. |
| Practitioner | Controls change timing as well as save conditions | MUST | FIXED: "differ in one step each" removed; they are called control cases, the table gives targets per row, waits are anchored to the end of typing, and the timing differences (3 s, 8 s, 12 s) are stated. |
| Practitioner | Pre-kill status needs its trial denominator | MUST | FIXED: re-checked all 24 losing rows in the log (all show the tab visible and the retrying status). Sentence now begins "In each of the 24 losing trials". |
| Practitioner | Two recovery observations do not establish a flush interval | MUST | FIXED: the general claim and "the same delay" for foreground writes are removed; the observed outcomes are given with their trial counts, and foreground timing is stated as unmeasured. |
| Practitioner | Outage duration alone does not determine loss | MUST | FIXED: now says what is at risk is every edit typed since saves started failing, that this is the mechanism and not a measurement, and that neither duration nor amount typed was varied. |
| Practitioner | Recovery check has no defined source or pass condition | SHOULD | FIXED: confirmed in the harness. A "Readback" item now says the kept-edit count was read on a page that does not load the sheet (before any take-back), then the sheet was opened for 4 s, then the server record was checked for every typed value. |
| Practitioner | "Six systems" has no engineering meaning; give browser version | SHOULD | FIXED: defined as game systems; browser build and host operating system added. |
| Practitioner | The two empirical sources cannot be inspected | SHOULD | DECLINED in part: the private records carry internal identifiers and paths that the publishing rules keep out. The post already gives the full results tables and the per-target breakdown, and now states the readback procedure and pass rule, which is the public extract. |
| Privacy | Reader not told whose app this is or that the loss was scripted | SHOULD | FIXED: added that the app is one this project builds and the cases were scripted against a development build, not reported by players. |
| Privacy | "One case it did not cover" understates the design record | SHOULD | FIXED: same change as the evidence finding on the design notes. |
| Privacy | Post publishes an open data-loss defect | SHOULD | FIXED: a change addressing it has since been merged into the development version; the post now says so and that it is not deployed. Bucket unchanged (not a security hole). |
| Privacy | "Six systems" unexplained | NIT | FIXED: same change as the evidence finding on systems. |

### Open questions
- The merged change has not been tested against a real browser kill, only a page freeze. Whether an edit survives a kill in the first seconds after it is written while the tab is in front is still unmeasured.
- The Chrome and MDN statements were not re-checked online during review (no network allowed); the paraphrase matches the reviewers' and the reviser's knowledge of both pages.
- The merged change is not deployed. If it is deployed before publication, the "What changed after" section should say so.
