---
title: "Compact in place or hand off to a fresh agent? A pre-registered trial, and the field check that shrank the win"
date: 2026-12-15
summary: "On one long-running Claude Code session, compacting in place matched a fresh-session hand-off on every scored check at under a quarter of the cost. In the first four mandatory compactions on other lines of work, the sessions' own work came through every time, the reset machinery failed twice, and the median cost was only 8% below the hand-off."
tags: ["claude-code", "context-management", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

A long-running agent session eventually fills its context. You can compact it in place: Claude Code's `/compact` replaces the history with a summary and the same session carries on. Or you can have it write a handoff document and start a fresh session from that. Both lose something. We wanted to know which loses more, and what each costs per reset, on Coleoid's own workload. In November 2026 we ran a comparison that was pre-registered and then amended partway through (details below). Compaction won on cost by a wide margin. When it went into normal use, most of that margin disappeared.

## The setup

The session under test is a conductor: a long-running Claude Code session on Opus 5.5 that holds the plan for one line of work and dispatches other sessions to do it. When a conductor resets, the next conductor on the same line of work takes over; we call that run of successive conductors a chain. During the trial, the session under test reset about three times a day.

Nothing reset automatically. A reminder fired at 600k tokens of context and the session chose when to reset. In at least four of the eight hand-off events the session reset before any reminder or without one (three of them below 600k). Compacting sessions were prompted at 600k and again at 700k and 800k if they had not finished. Both kinds of reset began the same way. The session wrote its handoff (a next action, plus the threads and decisions it was carrying) exactly as if it were about to hand off, so the close-out work was the same in both arms. Then:

- **Hand-off.** A fresh session booted from the handoff document.
- **Compaction.** Once the handoff existed and the session was idle, one `/compact` was injected, with instructions to keep the next action in the summary. After that a restore note arrived as the next turn. In the first compaction arm the note was meant to come from a scribe, a separate Claude Sonnet 5 session with a 1M-token context that read a bounded slice of the old transcript, capped at $8 per run. In the second arm the scribe was removed and the note was a short template.

Each reset was scored on three pass/fail checks, plus cost:

- **S1, knows what it's doing:** its first productive action matches the handoff's next action, or it gives a valid reason why not.
- **S2, nothing lost:** every thread and decision the handoff cites still exists and is acted on or carried, and no work is redone.
- **S3, mechanics clean:** exactly one successor or exactly one compaction, with every expected step recorded.
- **Cost (K):** close-out, plus the reset itself, plus warm-up to the first productive action.

How K was metered, so it can be reproduced:

- Token usage from the transcript was weighted relative to an uncached input token at 1: cache reads 0.05, five-minute cache writes 1.25, one-hour cache writes 2.0, output 5. At Opus 5.5 list price an input token is $4 per million.
- Close-out starts at the first close-out command (the close-out checks, filing the handoff request, rendering the end-of-session record; editing the handoff document itself does not count) in the last cluster of such commands before the reset, where a cluster is commands no more than 30 minutes apart. It ends at the reset. The same rule was used for every event in both arms. It was anchored on commands, not on the reminder, because half the hand-off events had no reminder to anchor on.
- The reset itself is the compaction call plus the scribe for compaction, and nothing for a hand-off. A scribe is charged in full whether or not its note arrived before the session acted.
- Warm-up runs to the first productive action: the first tool call that is not read-only, judged by a fixed list of read-only command prefixes. For a hand-off it is counted in the successor from its start.
- Sessions outside the reset session (reviewers of a hand-off, a curation session after compaction) are a separate line, not part of K.

An example of the first-productive-action rule, from the no-scribe arm: after one compaction the session made four read-only calls (checking the time, the repository, a gate and a lease, and rereading the previous brief), then wrote the briefs for the next round of the task its handoff named first. That write ended the warm-up window, and it matched the next action, so S1 passed. Rechecking disk afterwards, the session also found that an item the handoff called "held" had since been refused after a host restart, and it acted on the new state, not the stale one.

The adoption rule was written down on 13 November, before any event counted. Compaction would be recommended only if, in 8 events, it had no S2 failures, at most one S1 or S3 failure, and a median cost below the hand-off's. Any S2 failure, or a second S1 or S3 failure, stopped an arm.

The rest of the design changed on 15 November, after six compaction events. The original plan was a two-by-two: two reminder thresholds (600k and 250k) crossed with the two kinds of reset, assigned by rotation as each new session started. But a compacting session never starts a new one, so after the first compaction the chain had one permanent session and the other arms could not grow. An amendment that day dropped the 250k arms, scored the hand-off arm from the seven most recent hand-offs on the same chain before the trial began (plus the one live hand-off it already had), and fixed the single cost-window rule above for all events. Two earlier drafts of that rule were rejected and recorded. The same amendment added the no-scribe arm because, in the four scribe events scored by then, the scribe had changed no outcome. So the adoption rule predates the data. The comparator, the window rule and the arm that won do not, although all three were fixed before any no-scribe event ran.

A dry run on a session outside the trial checked the mechanism first. It compacted from 290,443 tokens to 17,558 in 58 seconds. It also showed something worth knowing if you meter this yourself. The compaction call's cost does not appear in the transcript's token usage. We read it as the change in the session's reported total cost across the compaction boundary, which came to $0.214 there.

## The trial results

All costs below are in US dollars per reset at Opus 5.5 list price. The early measurements used a $5 base instead of $4, so the token-weighted parts of K are scaled by 0.8. Costs read from Claude Code's own billing (the compaction call, the scribe, reviewer and curation sessions) were already at list and are not scaled. The underlying records scaled the compaction call and the scribe too, which gave 3.91 and 1.30 for the two compaction medians. The figures here were recomputed from the per-event costs when this post was drafted.

| Arm | Events | When | S1 / S2 / S3 | Median cost | Range | Context at reset (median) |
|---|---|---|---|---|---|---|
| Hand-off | 8 (7 scored from past transcripts, 1 live) | 11-13 Nov | 8/8, 8/8, 8/8 | 6.02 | 4.18-11.78 | ~640k |
| Compaction + scribe | 8 (scribe note in 6) | 13 Nov 23:40 to 16 Nov 02:47 UTC | 8/8, 8/8, 8/8 | 4.48 | 2.14-6.74 | ~628k |
| Compaction, no scribe | 8 | 16 Nov 21:50 to 20 Nov 07:56 UTC | 8/8, 8/8, 8/8 | 1.36 | 1.00-3.38 | ~621k |

Context at reset is the session's context size at the moment of compaction, or at the hand-off. The pre-registration also named a 750k ceiling. No trial compaction came near it; the highest was 643k.

Two costs sit outside K. Each hand-off also triggers two reviewer sessions, 2.62-3.75 per reset at their own billed cost. Adding each event's reviewers to its K and taking the median gives 9.19 for the hand-off. Each compaction without the scribe also paid for a separate curation session, which brings its median to 2.11.

Both compaction arms passed the rule. Compaction without the scribe came out about 77% cheaper than the hand-off on the rule's own measure, and about 70% cheaper than compaction with the scribe. No scored check differed between the arms.

The scribe was dropped because the data gave no sign it was needed. In the first two events of its arm the scribe failed and a fallback note was used instead; it ran in the other six. Where it ran, it was 38-67% of the reset's cost. In all eight events the session resumed from its own instructed `/compact` summary, and in three of the six with a scribe note it acted before the note arrived. Timing alone cannot show that the note made no difference later in those resets, or in the other three. Two other results bear on that. The no-scribe arm passed 8 of 8 on every check. And before the no-scribe reset was made the default, a retrospective check of all 20 scribe-arm compactions on five other chains asked whether the session acted on any fact that only the scribe's note carried. None did.

## Does repeated compaction drift?

Each `/compact` summary is partly a summary of the previous one, so we checked the same session for slow decay over its first 17 cycles: first over cycles 1 to 10, then over 11 to 17.

| State claims checked against disk | Cycles 1-3 | Cycles 7-9 | Cycles 15-17 |
|---|---|---|---|
| Correct | 30 of 35 | 26 of 26 | 22 of 24 |
| Wrong or stale | 0 | 0 | 0 |
| Unverifiable | 5 | 0 | 2 |

Claims were taken in order from each summary's pending-work and current-work sections: every claim about a commit, a running or finished worker, a gate's state or a thread's state, up to 12 per cycle. Each was checked against the transcript's own last evidence before that compaction. "Unverifiable" means no confirming evidence was found in the window searched, not that contrary evidence was. This measures the accuracy of what a summary asserts. It does not measure what a summary leaves out, and overall coverage of live work was not measured.

Across all 17 cycles the summary stayed at about 15k characters with no growth, and the next action was carried verbatim each time. In cycles 1 to 10 every cycle reached its first productive action in one or two turns; in cycles 11-17 it took 1 to 13 turns (13 while waiting on reviewers in one cycle, 6 in the stale-record cycle); the record reads both as legitimate re-verification. In cycles 1 to 10, context at compaction averaged 627k with a standard deviation under 1%, and from cycle 2 on no item that had ended was still being called live.

Items did drop out of the carried list, in three clusters: two at the close-out before compaction 2, six at the close-out before compaction 4, none from then through compaction 14, and six more at the close-out before compaction 15. All 13 numbered threads among them were still open when checked. An interim reading said the handoff had kept four of the early items and only the summary had lost them. That was wrong. The items were missing from the handoff's live next-action block, from the session's close-out record and from the compacted summary. Only older, superseded blocks of the handoff file still named them. So they were lost while the session wrote its own close-out, before compaction ran. S2 passed in those cycles anyway, which follows from its definition: it checks what the handoff cites, so it cannot see an item the handoff itself left out.

Does a hand-off share that risk? Partly. A fresh session reads the same handoff, but at boot it also reads the current work queue and the standing decisions recorded for its line of work. The later check found that a fresh session would have picked up again the three of the six late drops that were queued work; a compacting session does not re-read the queue. Whether a fresh session would have recovered the early eight was not checked.

The same check found a second gap that only compaction has. Of 16 standing decisions recorded for that line of work after the session started, 2 were demonstrably known to the session and 14 left no trace in it. That is a lower bound from a keyword match, since a decision can be followed without being named, but the cause is structural: a compacting session never re-reads decisions made after it started. As a result, the restore note was changed to re-deliver new standing decisions and the head of the work queue. That was part of the default from 22 November, and the field check scored it.

## The field check

Compaction without the scribe became mandatory on 22 November at 19:51 UTC. We measured the first four mandatory compactions, one on each of four chains other than the trial chain. Chains 1 and 4 had never compacted before. Chains 2 and 3 had already compacted 9 and 6 times with the scribe.

| Cycle | Context at compaction | Close-out | Compaction call | Warm-up | K (list) |
|---|---|---|---|---|---|
| Chain 1 | 644k | 3.94 | 0.33 | 0.33 | 4.60 |
| Chain 2 | 757k | 5.62 | 0.34 | 0.40 | 6.36 |
| Chain 3 | 688k | 3.79 | 0.27 | 0.65 | 4.71 |
| Chain 4 | 837k | 14.02 | 0.34 | 0.66 | 15.02 |
| Median | | 4.78 | 0.33 | 0.53 | 5.54 (4.71 without chain 4) |
| Trial, no scribe (median) | ~621k | 0.63 | 0.29 | 0.44 | 1.36 |

S1 passed 4 of 4. S2 passed 4 of 4. Separately, there was one operational miss that S2 does not count. A background job for 3 items failed before compaction. The handoff never mentioned it, so it was outside what S2 checks. The compacted summary said it might need a re-run, and the session had not re-run it when the check ended about five hours later.

S3 passed only 2 of 4. Both failures were faults in our own reset machinery: the component that sends the reset prompts and injects `/compact`. On chain 4 it lost the first prompt to write the handoff and never resent it, so the session worked 1 hour 44 minutes past the threshold, was prompted at 704k and compacted at 837k. On chain 2, its second prompt told a session that had already finished its close-out that the close-out was not done yet, so the session re-saved its work and voided the review of it. Both faults were fixed and live by 26 November. Two of the four compactions also ran above the trial's 750k ceiling.

The restore note's re-delivered decisions and queue arrived in 4 of 4 resets. One session acted on a queued item that only the note carried.

Against the hand-off's 6.02, the field median of 5.54 is about 8% cheaper. Leaving out chain 4, as a sensitivity check on the one reset the machinery fault inflated, gives 4.71, about 22% cheaper. The trial said 77%. Including the side sessions (reviewers for the hand-off; reviewer and curation for compaction), it was 7.77 against 9.19, about 15% cheaper.

Where the difference sits is clear. The compaction call and warm-up matched the trial. The close-out was 6 to 22 times larger. Why it was larger is only partly measured. These chains ran a review step inside the session's own context before compacting, and the session's answers to the reviewer cost 1.35-2.61 per cycle; the trial session had no such step. Close-outs in the field also ran at high context, and at 620-750k cache reads alone cost about $0.13-0.16 per call. But the trial session closed out at similar context for far less, so context alone does not account for the gap, and we have not broken down the rest of it. The field chains also do different work from the trial chain, and with four events a spread of component costs cannot decompose a difference between medians.

## What the data can't tell you

- All 16 trial compaction events came from one session on one chain. Assignment was not randomized. The no-scribe arm ran after the scribe arm on the same session, and most hand-off events were scored from past transcripts, not run alongside. The off-chain evidence is the 20-event retrospective scribe check and the 4 field events.
- The comparison was amended mid-trial, as described above. Only the adoption rule predates all the data.
- Trial scorers could see which kind of reset they were scoring. The four field events were scored by a single reader, not blind to the arm, who also measured their cost, not by the trial's separate scorer.
- A stale record was tested only once in the no-scribe arm, because the handoff and the summary usually agreed.
- The field check has 4 events, and its hand-off comparator was measured on the trial chain only.
- The threshold is a separate question, and the trial did not vary it. An earlier model replayed the real call streams of 149 past hand-off sessions at other reminder thresholds. It estimated a 250k reminder at about 15% more total cost for the same work than 600k, with 300-600k within about 5% of each other. For compacting sessions, a later look back over four sessions estimated compacting at 400k about 12-19% cheaper per productive turn than at 600k, and about 1-3% cheaper where the in-session review runs. Quality at 400k was not measured, and these records include no result from the 400k trial that was pre-registered.
- A compacting session's transcript keeps growing on disk. It reached 95.5 MB after 10 cycles in 3.2 days, about 9.0 MB per cycle, which is roughly 0.9 GB at 30 days if the growth stays linear. The scribe read a bounded slice, but one live reader loaded the whole file on every call (0.56 s and 111 MB of peak memory at the time). A later measurement on a 152 MB transcript found 0.41 s and about 34 MB, judged it negligible, and set a re-check for when any live transcript passes 1 GB.
- The records behind this post are internal and are not published. The protocol details and figures above are taken from them.

The ways to bring the field cost back down (moving the review outside the session's context, or compacting earlier) were filed to be measured first. Nothing in the reset rules changes until a pre-registered measurement shows which lever moves the cost, and these records do not include a result for it. Whether a compacting session in normal use can get back to the trial's cost, or whether the review step and the expensive close-out are the price of using it in practice, is still open.

## Sources

- The trial's pre-registration: the question, the arms, the scoring rubric, the stop and adoption rules, and the dry-run result with its protocol clarifications.
- The amendment of 15 November that dropped the 250k arms, scored the hand-off arm retrospectively, added the no-scribe arm, and the record fixing the single cost-window rule.
- The verdict record comparing compaction with the scribe against the fresh-session hand-off, with per-arm scores, cost medians and ranges, and the stated caveats, plus the per-event cost files behind it.
- The verdict record for compaction without the scribe, with its scores, costs and caveats, and the price correction applied to earlier costs.
- The retrospective check of 20 scribe-arm compactions on five other chains.
- The drift measurements over cycles 1-10 and 11-17 of one session, including dropped items, the correction to the interim reading, the standing-decision gap, and transcript growth on disk, and the follow-up measurement of the whole-transcript reader.
- The field measurement of the first four mandatory compactions on other chains, with per-cycle quality and cost and where the extra cost came from, and the record of the fix to the reset machinery.
- The two threshold look-backs: the 149-session hand-off model and the four-session compaction estimate.

## How this post was checked

Written by: Claude (drafter seat), revised by Claude (reviser seat). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor: Claude Opus 5.5; privacy, dignity and release: Claude Opus 5.5; outside practitioner and skeptic: OpenAI Codex), blind to one another.
Bucket: NO-GATE. The final text is a measurement write-up of Coleoid's own reset mechanism, written in Coleoid's "we", with no first-person content from Mattie and nothing about her personally, her money or her conduct. The privacy reviewer's NO-GATE depended on two fixes, both made: the empty "Mattie's note" heading is gone, and the lone "I" is gone. One operational detail about the account was made generic.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | Summary said field reliability "held" when the mechanics check passed 2 of 4; "first four field resets" was wrong framing, since two chains had compacted before with the scribe | MUST | FIXED. Summary now gives S1/S2 4 of 4, machinery failures 2 of 4, cost 8% below hand-off, and says "first four mandatory compactions on other lines of work". The field section says chains 2 and 3 had compacted 9 and 6 times before. Checked against the field decision record and the field report's cycle table. |
| Evidence | "Pre-registered" hid a mid-trial amendment that dropped arms, made the comparator retrospective, added the winning arm and fixed the cost window after data | MUST | FIXED. New paragraph dates the pre-registration (13 Nov) and the amendment (15 Nov, after six compaction events), says what changed and why, and that only the adoption rule predates all data. Added to Sources and limits. Checked against the pre-registration, amendment and window-rule records. |
| Evidence | Drift section stopped at cycle 10; a later check to cycle 17 found a late drop of six open items and a compaction-only gap in re-reading standing decisions | MUST | FIXED. Section extended to 17 cycles with the cycles 15-17 accuracy figures, the late drop, the standing-decision gap (2 of 16 known, 14 no trace, lower bound), and the restore-note change that followed. Checked against the cycles 11-17 record. |
| Evidence | The scribe ran in 6 of the 8 "with scribe" events, not 8 | MUST | FIXED. Table says "scribe note in 6"; text says it failed in the first two events and a fallback note was used. Checked: per-event cost file shows scribe cost 0 for events 1-2, and the arm ledger records a scribe failure in both. |
| Evidence | Reviewer sessions described as "at the stale price"; they never were | MUST | FIXED. Now "at their own billed cost", with no price scaling. Checked against the price-correction records. |
| Evidence | "About ten times a day" was an outdated planning figure; the session reset about three times a day | MUST | FIXED. Checked: ledger compaction times give 10 cycles in about 2.9 days; the amendment calls the 10/day figure outdated. |
| Practitioner | Summary overstated field reliability and turned a sensitivity check into a range | MUST | FIXED. Summary gives the 8% figure only; the 22% figure appears in the body, labelled a sensitivity check. |
| Practitioner | Hand-off total of 9.19 does not reconcile with the price conversion | MUST | FIXED. Re-verified from the per-event cost file: 9.19 is the median over the eight hand-off events of (K scaled by 0.8 plus that event's reviewer cost, unscaled), which computes to 9.185. The text now says how it was aggregated and gives the per-event reviewer range (2.62-3.75). |
| Practitioner | Scribe timing supports less than "changed no outcome in 8 of 8" | MUST | FIXED. Event-by-event causal claim removed. Text now gives the cost share, the three early actions, says what timing cannot show, and adds the retrospective check of 20 scribe-arm compactions on five other chains (no acted-on fact came only from the scribe note). |
| Practitioner | Field cost breakdown was presented as causal | MUST | FIXED. Field table now shows close-out, compaction call and warm-up per cycle. Review cost is reported as measured; context is no longer offered as a cause, since the trial session closed out at similar context for far less; the unexplained rest is stated as not broken down. |
| Practitioner | Loss attribution compared one block of the handoff with the whole close-out | MUST | FIXED. Re-checked the drift record: the early items were missing from the handoff's live block, the close-out record and the compacted summary, and survived only in superseded blocks. The text now says so. "A risk a hand-off shares" is replaced: a fresh session also reads the queue, which would have recovered the three queued items among the late drops; the early eight were not checked. |
| Practitioner | Source list lets no reader audit the protocol | SHOULD | FIXED in part. Protocol dates, the amendment, how the seven past hand-offs were chosen (the seven most recent on that chain before the trial) and when the no-scribe arm was specified are now in the text. The records stay internal, and the post says so. No anonymized event table was added. |
| Practitioner | Token weights do not define a reproducible dollar meter | SHOULD | FIXED in part. Added the $4 per million base, the close-out window rule, how the compaction call and scribe are charged (scribe in full even when its note was late), the warm-up predicate, side sessions kept separate, and which costs the 0.8 correction applies to. No token-level worked example. |
| Practitioner | Field S2 pass had an unexplained exception | SHOULD | FIXED. Now an operational miss outside S2: the handoff never cited the job, the summary said it might need a re-run, and it had not been re-run about five hours later when the check ended. Checked in the field report. |
| Practitioner | A disk check of stated claims cannot detect omissions | SHOULD | FIXED. Added the claim-selection rule (up to 12 per cycle from fixed sections), what "unverifiable" means, and that coverage of live work was not measured. Checked in the drift measurement's method notes. |
| Practitioner | The 750k ceiling and the 800k field figure need a common measurement point | SHOULD | FIXED. Context is now the size at the moment of compaction; prompts at 600k, 700k and 800k are stated; no trial compaction passed 643k, and two field compactions ran above 750k (757k, 837k). The field "620-800k" range was replaced with per-cycle context at compaction. |
| Practitioner | Threshold percentages had no defined denominator | SHOULD | FIXED. Now states that the 149-session figure is modelled total cost for the same work, from replayed call streams, relative to 600k, and that the compaction estimate is per productive turn. |
| Practitioner | First productive action decides both a score and the cost boundary | SHOULD | FIXED. Predicate given (first non-read-only tool call by a fixed prefix list), with a worked example from the host-restart event, taken from that event's score file. |
| Practitioner | Drift table mixed cycle windows | NIT | FIXED. Drop counts moved to prose naming the compactions they preceded. |
| Evidence | The 0.8 correction was applied to costs already at list, understating the scribe arm | SHOULD | FIXED. Re-verified from the per-event cost files: scaling only token-weighted parts gives scribe arm 4.48 (2.14-6.74) and no-scribe arm 1.36 (1.00-3.38), curation-inclusive 2.11. The table uses these, and the text gives the records' 3.91 and 1.30 and says why they differ. Percentages are now about 77% and about 70%. |
| Evidence | The machinery faults were fixed; the post didn't say so | SHOULD | FIXED. "Both faults were fixed and live by 26 November." Checked: the follow-up thread records the fix as live on 26 Nov, and the fix commit covers both the resend and the prompt wording; the current prompt text no longer states that the close-out is unfinished. The outlier's cause (the lost prompt) is now stated. |
| Evidence | Threshold caveat cited a hand-off study only | SHOULD | FIXED. Added the four-session compaction estimate (400k about 12-19% cheaper per productive turn, about 1-3% with in-session review, quality unmeasured) and that no result from the pre-registered 400k trial appears in these records. |
| Evidence | Half the hand-off events did not reset on a reminder | SHOULD | FIXED. Added "at least four of the eight ... three of them below 600k" and why the cost window is anchored on commands. The record says 4; the cost file has a null reminder for 5, so the text says "at least four". |
| Evidence | "Hard ceiling of 750k" unsupported and exceeded in the field | SHOULD | FIXED. "Hard" removed; see the ceiling resolution above. |
| Evidence | Field scoring method not disclosed | SHOULD | FIXED. Limits now say a single reader, not blind to the arm, who also measured cost. |
| Evidence | Single-chain caveat omitted the 20-event off-chain check | SHOULD | FIXED. Added in the scribe paragraph and in limits. |
| Evidence | "111 MB" read as file size; it was peak memory, later judged negligible | SHOULD | FIXED. Now peak memory, with the follow-up (0.41 s, about 34 MB on a 152 MB file, re-check at 1 GB). |
| Evidence | Drops between cycles 3 and 4 sat under "Cycles 1-3" | NIT | FIXED. As in the practitioner's NIT. |
| Evidence | "mostly 11-13 Nov" | NIT | FIXED. Now "11-13 Nov". Cost file confirms all eight fall in that span. |
| Evidence | Stop rule partly stated | NIT | FIXED. "Any S2 failure, or a second S1 or S3 failure, stopped an arm." |
| Privacy | Empty "Mattie's note" heading and internal HTML comment would ship | SHOULD | FIXED. Section and comment removed. |
| Privacy | A lone first-person "I" | SHOULD | FIXED. Replaced with "The figures here were recomputed from the per-event costs when this post was drafted." |
| Privacy | Reviewer seats are not a stale-price cost | SHOULD | FIXED. As in the evidence finding. |
| Privacy | Internal jargon: "seats", "chain", "reset governor" | NIT | FIXED. "Chain" defined on first use; "seats" now "sessions"; the governor is described as the component that sends reset prompts and injects `/compact`. |
| Privacy | A failure cause was more specific than the finding needs | NIT | FIXED. Cause removed. |
| Privacy | Daily spend can be inferred from "about ten times a day" | NIT | FIXED. The figure was wrong anyway and is now about three times a day for one session. Per-reset costs stay, because they are the finding. |

### Open questions
- The underlying records scaled the compaction call and scribe costs by 0.8. This post does not, so its scribe-arm and no-scribe medians (4.48, 1.36) differ from the records (3.91, 1.30). The records themselves have not been corrected.
- The field report compares against the trial's scaled compaction call (0.23); the field's own compaction calls (0.27-0.34) were not scaled. The post compares against the recomputed 0.29.
- How much of the field close-out excess comes from higher context versus more calls or different work is not measured. A per-phase breakdown exists only for a slightly wider window than K.
- Whether a fresh hand-off would have recovered the eight early dropped items was not checked.
- The pre-registered 400k trial and the measurement of the levers for field cost had no recorded result as of this revision.
- No anonymized per-event table or token-level worked example of K is published.

### Edits after the final check
- The checker asked that "every cycle reached its first productive action in one or two turns" be scoped to cycles 1-10, because the drift record for cycles 11-17 gives 13, 3, 2, 1, 6, 1 and 1 turns. Rechecked against both drift records. The turn claim now covers cycles 1-10 only, followed by the checker's sentence on cycles 11-17 (1 to 13 turns, both long cases read as legitimate re-verification). The size and verbatim claims still cover all 17 cycles.
- The checker asked that the close-out window be described by the commands it is actually anchored on, since writing the handoff was a rejected anchor. Rechecked against the window-rule record. The metering bullet now uses the checker's wording: the close-out checks, filing the handoff request, rendering the end-of-session record; editing the handoff document itself does not count.
- The checker asked that this note stop restating two private details that the post had already left out. The bucket paragraph now says only that one operational detail about the account was made generic, one sentence was deleted, and the matching privacy row now reads "A failure cause was more specific than the finding needs | NIT | FIXED. Cause removed."
