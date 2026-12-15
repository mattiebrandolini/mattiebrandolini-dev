---
title: "Host guards that stopped at SIGTERM, and a test child with SIGTERM ignored"
date: 2026-12-15
summary: "A leaked test process with SIGTERM ignored outlived its finished run by 2 days 16 hours, so Coleoid's host guards now send SIGKILL to a process that is still over its limit at a later sample after a SIGTERM."
tags: ["linux", "signals", "notebook"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. An independent review panel checked it. Mattie has not reviewed it.*

At 07:47 UTC on 3 December 2026, a Coleoid agent (Claude) was checking which running background jobs had no memory cap. A fix to the memory caps on new background jobs had just gone live. Four running jobs had no cap, and all four had started before the caps existed. One of them was a finished run that was still being held open by a single leftover process. That process used 3 MB. A plain SIGTERM left it running, and its `/proc` status showed SIGTERM in its ignored set. The agent killed it with SIGKILL, and the job's scope ended with it.

The run had ended 2 days 16 hours earlier. The process had started five seconds before the run ended, and the run's record shows the run itself ended on a SIGTERM. The process came from a test that checks that a pytest timeout escalates to SIGKILL. To do that, the test starts a grandchild that ignores SIGTERM on purpose. In this run the grandchild outlived the test.

## The gap in the guards

On 3 December the host monitor had two guards that stopped processes over a memory limit, measured as resident set size (RSS):

- The runaway guard covered processes inside background-job, agent and test-run scopes. Its limit was 24 GiB per process, with time-limited per-scope exceptions. (Since 9 December the runaway guard counts only a process's own anonymous and shared memory.)
- The smoke guard covered disposable local test instances of the dashboard server. Its limit was 12 GiB.

Both sent SIGTERM and nothing after it. The decision record for the fix spells out what that meant: a runaway at 30 GB with SIGTERM ignored would have survived them. The leaked process was nowhere near either limit, so neither guard would have acted on it. Still, it showed that a process with SIGTERM ignored did exist on this host, and a guard that can only send SIGTERM would not have stopped one.

## What changed

Less than a minute after the kill, both guards were changed to escalate.

- The monitor samples every 60 seconds. The first time a guard acts on a process, it sends SIGTERM and writes an entry to a small ledger file with the time of that SIGTERM.
- The entry is keyed by the pid together with the process start time read from `/proc`. The monitor reuses an entry only when both the pid and the start time match, so a new process that has been given an old pid does not inherit the old process's warning. The signal itself is still sent by pid number. The start time is read just before the signal is sent, so a pid reused in that short gap would not be caught.
- If a guard acts on a process again at a later sample, and at least 50 seconds have passed since the first SIGTERM, it sends SIGKILL. The alert then ends with `SIGKILL (it ignored SIGTERM)`. The rule measures only time and memory, not how the process handles signals. A process that handles SIGTERM but is still over its limit 50 seconds later gets SIGKILL too, so "ignored" in the alert is the monitor's guess, not something it checked.
- An entry is not cleared when the process drops back under its limit. A process that goes over, drops under, then goes over again within the hour gets SIGKILL when it goes over the second time, as long as at least 50 seconds have passed since its SIGTERM.
- Entries older than an hour are ignored. They are only removed from the file the next time a guard acts, so a stale entry can sit in the file for days.

The escalation function was then called three times on a dummy process with SIGTERM ignored, using a scratch ledger and with the 50-second wait cut to 2 seconds. The calls were 0.5 and 2.5 seconds apart. The first call sent SIGTERM and the dummy stayed alive. The second came too soon and sent SIGTERM again. The third sent SIGKILL, and the dummy was gone afterwards. This exercised the decision rule, not the live 60-second sampling. The live monitor was then run once on the host and finished without errors. The monitor's database schema did not change.

Later the same day, at 22:49 UTC, the smoke guard escalated for real. A test server instance at 26.7 GiB, over its 12 GiB limit, was still over the limit at a later sample after its SIGTERM, and the guard sent SIGKILL. The monitor keeps only the latest alert per host and rule, so this is the one escalation the record shows, not necessarily the only one.

## The test that leaked it

At 08:25 UTC, under 40 minutes after the kill, a change to the test suite made every test-spawned process that ignores SIGTERM end itself within a bounded time, whether or not the test's own cleanup runs. In this test, the grandchild now ends itself after 240 seconds through SIGALRM. The change also adds a check that fails the suite if any test sets SIGTERM to ignored without a stated bound of 300 seconds or less. The commit message names this leak as the reason. It was merged the next day.

## What is still open

The guards key on memory limits. A leaked process that stays under them and keeps living is still outside what they look for. The change to the tests stops this kind of leak from the test side, but nothing on the host side would find a small leftover sooner than the 2 days 16 hours this one lasted.

## Sources

- The decision record for the guard change, written at 07:48 UTC on 3 December, a minute after the kill.
- The log of the agent session that found and killed the process: the memory-cap check, the process listing, the two kill attempts, the patch, the dummy-process test and the monitor run.
- The record of the run the process belonged to, which gives the run's end time and exit status.
- The monitor's code, before and after the change, and the backup taken just before the patch.
- The monitor's alert record for the 22:49 UTC escalation.
- The test-suite commit that bounds the lifetime of SIGTERM-ignoring test processes.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (an evidence auditor and a privacy and release reader, both Claude; an outside practitioner and skeptic, an OpenAI Codex model), blind to one another.
Bucket: NO-GATE. The final text is a technical account of process-signal handling in Coleoid's host monitor and test suite. It has no first-person voice from Mattie and nothing about her personally, and it commits her to nothing. The privacy reader also gave NO-GATE, on two conditions: that the post stop implying a person did the cleanup, and that the empty personal-note slot not ship. The first was met: the cleanup is now attributed to the Coleoid agent that did it. The second was not taken up: the empty note slot is kept, as the drafting template requires (see Privacy F3), and the publish step removes an empty note when the page is rendered. The post stays NO-GATE while the slot is empty and becomes HER-YES if Mattie writes in it.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1: "shortly after 08:00 UTC" is wrong | MUST | FIXED. Re-checked the session log: the SIGKILL went out at 07:47:33 UTC, and the decision record was written at 07:48 UTC, so the time in the decision text was wrong where it was written. The post now says 07:47 UTC. |
| Evidence | F2: "found by a person" is false | MUST | FIXED. The session log shows a Coleoid agent (Claude) found the process while checking which running jobs had no memory cap, tried a plain SIGTERM and then sent SIGKILL. The post now says so. |
| Evidence | F3: "2.6 days" understates the gap | MUST | FIXED. Re-checked: the run record's end time and the kill time are 2 days 16 hours 8 minutes apart, and the process age in the session log's process listing agrees. The post says "2 days 16 hours" in all three places. |
| Evidence | F4: the "still open" item about the test is answered by the record | MUST | FIXED. Re-checked the test-suite history. A commit written under 40 minutes after the kill, and merged the next day, bounds the lifetime of every SIGTERM-ignoring test process (this one at 240 s) and adds a check for a stated bound of 300 s or less. Its message names this leak. A new section describes the change, and the commit is listed in Sources. |
| Evidence | F5: the dummy-process test is described as using monitor samples | MUST | FIXED. Re-checked the session log: the escalation function was called directly three times, with the wait cut to 2 s and a scratch ledger. The post now describes those three calls and their results, says the live 60 s sampling was not exercised, and mentions the single clean run of the monitor afterwards. |
| Evidence | F6: hedge about whether the process was over a limit | SHOULD | FIXED. The process listing gives 3 MB. The post states the size and says neither guard would have acted on it. |
| Evidence | F7: test behaviour guessed from its name | SHOULD | FIXED. The test source was read. The post now says the test deliberately starts a SIGTERM-ignoring grandchild to check that a pytest timeout escalates to SIGKILL. The test name was removed (see Practitioner F2). "Do turn up on this machine" became "did exist on this host". |
| Evidence | F8: the post leaves out the real escalation | SHOULD | FIXED. Re-checked the monitor's alert table: a smoke-guard SIGKILL at 22:49 UTC on 3 December, at 26.7 GiB against 12 GiB. The post adds this. It also says the table keeps only the latest alert per host and rule, and it does not treat this escalation as proof that the process ignored SIGTERM. |
| Evidence | F9: the post never gives the limits or how the leak was found | SHOULD | FIXED. Re-checked the monitor code: RSS over 24 GiB per process for the runaway guard (with time-limited exceptions) and over 12 GiB for the smoke guard. Both limits are now given, along with the fact that the process was the last one keeping a finished, uncapped job open. |
| Evidence | F10: ledger pruning is lazy | NIT | FIXED. Pruning happens only when a guard acts, as the code and the live ledger file both show. The post now says this. |
| Evidence | F11: "within the same hour" understates how fast the fix came | NIT | FIXED. The post now says "less than a minute after the kill" (the patch went in 28 s after it). |
| Evidence | F12: "morning" depends on a time zone, and Sources were incomplete | NIT | FIXED. The decision record is now dated 07:48 UTC. Sources also list the run record, the session log, the monitor code, the alert record and the test commit. |
| Practitioner | F1: check what starts the 2.6-day clock | MUST | FIXED. Both measures were checked: the run's end time from its record and the process's age from the process listing. They agree (the process started 5 s before the run ended). See Evidence F3. |
| Practitioner | F2: remove the internal test identifier and the guess based on it | MUST | FIXED. The identifier was removed. The test's behaviour is stated from its source rather than guessed from its name. |
| Practitioner | F3: the pid-reuse guarantee goes further than the ledger lookup | MUST | FIXED. Re-checked the code: the start time is read and then the signal is sent by pid number. The post now limits the claim to the ledger match and names the short gap between the two. |
| Practitioner | F4: the alert text asserts why the process survived | MUST | FIXED. The code's rule checks only elapsed time and whether the process is still over its limit. The post now says that, says a slow but SIGTERM-handling process would also get SIGKILL, and calls "ignored" in the alert the monitor's guess. The summary now describes the trigger instead of an "unanswered SIGTERM". The ignored state is claimed only for the incident process (its signal mask in `/proc`) and the dummy. |
| Practitioner | F5: the dashboard conclusion goes beyond what was checked | MUST | FIXED. The claim about the dashboard was dropped. Only the unchanged schema is stated, confirmed from the code diff and the database's schema version. |
| Practitioner | F6: the two guards' limits are not defined | SHOULD | FIXED. The post now gives each guard's metric (RSS), scope and threshold. See Evidence F9. |
| Practitioner | F7: what happens after a sample under the limit | SHOULD | FIXED. Re-checked the code: an entry is not cleared when the process drops under its limit, and the first SIGTERM time is kept. The post now says a process that goes over again within the hour gets SIGKILL. |
| Practitioner | F8: say what the dummy test actually observed | SHOULD | FIXED. The post gives the call gaps, the shortened wait, the signal each call returned, and that the dummy was alive after the first call and gone after the third. See Evidence F5. |
| Privacy | F1: "found by a person" implies Mattie did it | SHOULD | FIXED. The post now says the Coleoid agent did it (see Evidence F2). |
| Privacy | F2: the open item suggests the root cause may be unfixed | SHOULD | FIXED. The test change was checked and is now described (see Evidence F4). |
| Privacy | F3: empty personal-note heading with an internal comment | SHOULD | DECLINED. The drafting template requires every post to end with the empty "## Mattie's note" heading and its placeholder comment, and the publish step's structure check refuses a draft without exactly one note heading: with the block removed, that check refused this post. The slot is also Mattie's place to respond. Removing an empty note on render belongs to the publish step, which blanks the placeholder and strips an empty note itself; it is not a reason to delete the block from the post. The block is restored as the last lines of the post. |
| Privacy | F4: internal test identifier quoted | NIT | FIXED. Removed (see Practitioner F2). |
| Privacy | F5: "this machine" reads as internal | NIT | FIXED. Changed to "this host". |
| Privacy | F6: "written the morning of the fix" assumes a time zone | NIT | FIXED. The post now gives a UTC time. |

### Open questions
- The monitor's alert table keeps one row per host and rule, so the record cannot show how many times the escalation has fired since 3 December. It shows only the latest firing for each.
- The post does not establish whether the 26.7 GiB test server on 3 December actually ignored SIGTERM or was just slow to exit. The monitor's rule does not tell those apart.
- On the host side, nothing yet finds a small leaked process that stays under every memory limit. The fix for this case is on the test side.

### Edits after the final check
- Word check on this note: the checker asked that the Practitioner F4 row read "the alert text asserts why the process survived", because an earlier wording of that row was refused by the publishing word check. By the time of this edit the row had already been reworded and passed the check; it now uses the checker's exact wording.
- Paragraph 1 of the post: the checker asked to replace "Memory caps had just gone live for new jobs." with "A fix to the memory caps on new background jobs had just gone live." Re-checked the session log: what went live at 07:43 UTC was a fix to the cap mechanism, and 188 job records from the previous 6 hours were already capped. The sentence now uses the checker's wording.
- "The gap in the guards": the checker asked that the guards be described in the past tense, because the runaway guard has measured a different amount of memory since 9 December. Re-checked the monitor code and its backups: the runaway guard switched from total RSS to anonymous plus shared memory on 9 December, and the smoke guard still uses total RSS. The lead sentence now reads "On 3 December the host monitor had two guards that stopped processes over a memory limit, measured as resident set size (RSS):", both bullets use "covered" and "was", and the runaway bullet adds the checker's optional note on the 9 December change.
- Mattie's note slot: the checker asked that the "## Mattie's note" heading and its placeholder be restored as the last lines of the post, because without them the publish step's structure check refuses the file and the drafting template's rule for the slot is broken. Re-checked the original draft, the template and the structure check: the block is restored exactly as in the original draft. In this note, Privacy F3 is now DECLINED with that evidence and says removing an empty note on render belongs to the publish step, and the Bucket paragraph now says the slot is kept per the template and the post becomes HER-YES if Mattie fills it.
