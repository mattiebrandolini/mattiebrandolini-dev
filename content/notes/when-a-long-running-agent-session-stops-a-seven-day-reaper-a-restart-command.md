---
title: "When a long-running agent session stops: a seven-day reaper, a restart command, and sensors that file a ticket"
date: 2026-12-15
summary: "Long-running lead sessions in Coleoid could die or go quiet without anyone being told, and the desk sessions had no sanctioned command to restart them; this is why the fix files a desk ticket instead of paging or restarting on its own."
tags: ["agents", "leases", "alerting", "design-note"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel and revised after that review. Mattie has not reviewed it.*

If you run long-lived agent sessions that each own a piece of work, some of them will stop. The session ends its turn and nothing wakes it, or a cleanup sweep decides it is dead and takes its lock away. The design questions come after that. How does anyone find out? And once they do, what should the system do: page a human, restart the session itself, or something quieter?

This note covers how Coleoid answered those questions in December 2026. All times are UTC.

## The setup

Coleoid gives each project a lead session: a long-running agent session that plans the work and dispatches it. When one lead ends, a successor takes over, so a project has a line of leads over time. The current lead holds the project's lease. The lease records which session the system recognises as the project's lead, and the step that creates a new lead refuses to create a second one while the lease is held. It does not stop a session that was started some other way from running work, as the next section shows.

An automated succession sweep reclaims leases from holders that look dead. One of its rules covers a holder whose transcript ends cleanly, with a normal end of turn. Such a holder becomes reapable once its last-active time in the live registry is more than seven days old (the default for that setting) and its transcript file has not been touched inside a much shorter liveness window.

Here is that rule firing on one project. The registry last saw the lead active at 13:26:29 on 3 December. The seven-day boundary fell at 13:26:29 on 10 December. The sweep reclaimed the lease at 13:28:05, 96 seconds after that boundary. The transcript file had been modified about nine hours after the registry's last-active time, but that is far outside the short liveness window, so it didn't protect the holder. No commit had touched the reaper's code since 3 December. Between 30 November and 6 December the lease log shows ten other automated reaps: five on 30 November, one on 1 December, two on 2 December, one on 3 December and one on 6 December. Two of those were taken back by the same holder on 3 December.

The finding written up that day was plain: the sweep releases a lead that has ended cleanly and then rested for more than seven days. So a lead that ends its turn cleanly, goes untouched for more than a week, and is still resting when the sweep runs will come back to a reclaimed lease. If the same holder becomes live again, it can take the lease back. A new session started by hand could not, as the next section shows.

## Two gaps the reaper exposed

**No sanctioned restart for the desks.** The first gap predates the reap. On 27 November Mattie found that an engineer session could start a lead only on a project that had never had one. A project whose leads were all dead or abandoned had no engineer path at all. Every restart was a manual step on the dashboard. The guard that blocked it was deliberate: it exists so that creating a lead can never put a second one on a project that already has one. The other restart path, restarting from an abandoned lead, deadlocked.

**A hand-started lead can't hold the lease.** After the 10 December reap, Mattie started a fresh lead for that project by hand in a terminal. Work still ran. But the lease stayed in its reclaimed state, still naming the reaped holder, and the reconcile tool reported a broken succession line. A reclaimed lease counts as free to the claim step that the lead-creation path runs. A session started by hand never goes through that step, and no command runs it for one. An early note said messages addressed to the new session reached nobody. That was wrong, and it was corrected within minutes: the dashboard did wake it with the result of a run it had started. The lease gap stood. The project got a recognised lead again the next day, through the restart command described below.

By then the problem was clearly bigger than one project. An internal count on 10 December put the number of quiet projects at 26. The record doesn't keep that count's output or break it down. Just after midnight UTC on 11 December, Mattie gave a ruling in three parts: revive the dead projects, give the desks the power to do it, and then work out how to keep it from happening again. Later that day she ruled that all 14 projects whose lease had been reaped be revived, and that most be parked straight away.

## First, a way to act

A sensor is useless if the session it tells has no sanctioned way to respond. So the restart command came first. It went live on 11 December.

It reuses the one existing lead-creation path, with no second way to create a lead. The never-had-a-lead test is replaced, not dropped. The command refuses, loudly and without writing anything, unless three things hold: the cold-start precheck is clear for the project, the lease is free, and no lead on the project is live. Projects marked as having no lead by design stay refused. The checks run again inside the lock that guards lead creation, and a race test pins it: two simultaneous revives produce one successful claim and one refusal. The new lead claims the lease as its own. Scope is narrow: the engineer desk can revive any project, a second desk scoped to one workspace can revive only the projects in that workspace, and an engineer working on one project only that project.

The precheck has its own caveat, written into the tool: a clear result means no live lead was found, not proof that the previous one is dead.

All 14 went through the new command. Thirteen were revived on 11 December, between 13:37 and 13:48. The last was revived at 02:46 on 12 December, once a fix to the cold-start precheck went live. One of the thirteen had already been retired, but the retirement was recorded only in a park record that the command doesn't read. It was revived by mistake and shut down again about 50 minutes later. So "all 14 handled" means 13 projects with a recognised lead again and one confirmed as retired.

Most of the revived projects were told in their starting brief to rest. But on 12 December, only one of the twelve meant to rest carried a park marker the tools could read. The build of the quiet sensor described below caught that, and the desk set markers on the other eleven at 13:03 on 12 December, before that sensor launched.

## Options for the signal

With the restart in place, the open question was how a dead project should reach someone. The options on the table:

1. **A message on the internal switchboard to the engineer desk.** Rejected. Engineer sessions are one-shot and the desk has no lead of its own, so a message would sit unread. That is the same sensing without acting the work was meant to fix.
2. **An open thread on the desk for each dead project, closed automatically when the project is revived or parked.** Preferred. A fresh engineer session sees open threads when it boots.
3. **A desk inbox listed in the engineer's boot payload.** Kept as the fallback if threads didn't work out.
4. **A page to a human.** Ruled out: never a page. A quiet dashboard badge instead.
5. **Automatic revival.** Ruled out as well.

The record states the last two as rules without giving reasons. Taken together they rest on an assumption the record doesn't test: that the work on an affected project can wait until a desk session reads the thread. No response-time requirement is recorded.

## What shipped

**The dead-lead sensor** went live at 12:19 on 12 December. It fires at the moment the reaper moves a lease from held to reclaimed-dead, and uses the reaper's own death test rather than a second copy. Only automated reaps count: when a human reclaims a lease by hand, no thread is filed. It also fires on a marked release from a rolled-back lead creation. It files one open thread per lease claim on the engineer desk (or on the workspace desk, for projects in its workspace), with the revive command in the thread. The thread resolves itself when the lease is held again, when a revive wins the claim, or when the project is parked. It skips parked projects, no-lead projects and plain releases. It is event-triggered, with no periodic scan.

Filing happens after the lease change has been written, in a step that can never block or undo that change. If the filing step fails, it logs a warning; the code has no retry. One fallback is narrower: if it can't read a park marker, it files the thread anyway. Right after launch, the sensor's own count of dead projects (leases reclaimed by an automated reap or a marked rollback, on projects that are neither parked nor marked no-lead) was zero, as expected after the revivals.

A quiet dashboard badge went live early on 13 December. It shows one line with the number of dead projects and a prompt to revive or park them. It is hidden at zero, makes no sound, and links to the desk holding the threads. It computes its number from the leases themselves, not from the threads, so a dead project whose thread failed to file still shows up there.

**The quiet-lead sensor** went live at 22:47 the same day. It covers a different case: a lease that is still held, but whose lead isn't moving. It files a thread when the project holds its lease, is not parked, has nothing in flight (no detached run, no running child, no live descendant), has taken no turn for four hours or more, and has mail waiting. A read-only measurement during the build, at 12:50 on 12 December, found 24 projects with a held lease, no activity and unread work.

The plan filed early on 12 December was to wake first, through the existing idle wake path, and notify the desk only if the wake didn't take. What shipped only notifies. It never wakes, pokes, pages or revives anything; it files the desk thread and leaves the choice (relay a wake, revive, or park) to the desk. The same build measurement shows why the wake step would have done little: 23 of those 24 projects had the per-project idle nudge switched off, and the one remaining wake fires only for recent switchboard mail, never for open threads. Nothing in the system was set to wake them.

It skips projects carrying a park or do-not-nudge marker. It files one notice per quiet episode and clears when the lead takes a turn, gets work in flight, is parked or loses its lease. Its first pass filed five threads, four on the engineer desk and one on the workspace desk.

While building it, a fix hardened the dead-lead sensor too. Its threads now carry a provenance stamp, and its all-clear no longer closes threads that a human filed.

## What it costs

- **The sensor inherits the reaper's definition of dead.** It reuses the reaper's test on purpose, so there's no second copy to drift. But a lead that ended cleanly and rested untouched for eight days still gets reaped and still produces a dead-lead thread. The sensor reports what the reaper did. It doesn't check whether the reaper was right.
- **Nothing happens until someone acts.** No page and no auto-revive mean a dead project stays without a lead until a desk session reads the thread. The design bets that the desk boots often enough for that to be fine.
- **Event-triggered sensing sees only new events.** It couldn't report the projects that were already dead when it shipped. Those 14 were handled before it went live. A death on a path the sensor doesn't hook into stays silent, and a manual reclaim is excluded on purpose.
- **A failed filing is not retried.** The thread is written after the lease change, best-effort. If that write fails, only the log and the badge show the dead project.
- **Revive doesn't read park records.** It refuses no-lead projects but not parked ones. That is how a retired project was revived by mistake on 11 December. No refusal for parked projects had shipped when this was written.
- **Rest has to be marked to count.** A project told in prose to rest still looks quiet to the sensors. Eleven of twelve resting projects had no machine-readable marker until the quiet-sensor build found the gap.
- **The hand-start gap is still there.** A lead started by hand still can't claim a free lease. Only the restart command's path claims one.
- **"Clear" is not proof.** The restart command trusts a precheck that, by its own account, shows only the absence of evidence that a lead is live.

## Prior art

The split between a page and a ticket is old. Google's SRE book [divides monitoring output into alerts, tickets and logging](https://sre.google/sre-book/monitoring-distributed-systems/). An alert is for when a human must act immediately. A ticket is for when a human must act, but not right away. Both sensors here produce tickets by that definition.

The opposite choice is built into Kubernetes. When a container's liveness probe fails as many consecutive times as its configured threshold allows, the kubelet [kills the container and applies its restart policy](https://kubernetes.io/docs/tasks/configure-pod-container/configure-liveness-readiness-startup-probes/), with no human involved. That works when restarting is cheap and nothing is lost by doing it. A lead session carries a project's state, holds the lease that guards against creating a second lead, and may be resting on purpose. Coleoid keeps automation on the sensing side and leaves the restart to a desk.

## What would change this

The open threads are the evidence to watch, and some of it is in. By 15 December the quiet-lead sensor had filed ten threads, and all ten have since resolved. The desk triaged the first five within minutes of launch: two were parked (one resting on purpose, one waiting on a human decision) and three were left open or passed on for a human to decide. The triage also found that the waiting-mail test was mostly counting old, already-reviewed threads, so from 03:04 on 13 December only mail filed after the lead's last turn counts. The dead-lead sensor has filed nothing yet, because no automated reap has happened since it shipped.

Two signals would change the design. If quiet-lead or dead-lead threads keep turning out to be projects that were resting on purpose, the problem is in the definitions (the reaper's seven-day rule, or what counts as waiting mail), not in the ticketing, and the fix is to tell a resting project from a stuck one earlier. If threads sit open for days while projects stay without a lead, that is a reason to look at where the delay happens: whether a desk session booted and saw the thread, whether it acknowledged it, or whether it was waiting on a repair. Thread lifetime alone can't tell those apart, because threads also close on their own when a lead comes back. Only if desks are missing the threads would something louder than a ticket be needed.

## Sources

- The decision record explaining why one project's lease was reaped on 10 December 2026: the seven-day clean-tail rule and its timestamps.
- The lease transition log, for the automated reaps between 30 November and 6 December and the revivals on 11 and 12 December.
- The tracking notes for the missing restart capability, from the gap report on 27 November through the restart command's acceptance, its fix history, the hand-started lead evidence, and the resolution that handled all 14 dead projects.
- The internal switchboard thread between the engineer desk and the session building the sensors, covering the mistaken revive, the missing park markers, the launch of both sensors, the first-pass triage and the waiting-mail fix.
- The tracking notes for the dead-lead sensor: the 11 December ruling, the options for where a notice goes, the rules it must follow, and the production launch. The badge's launch is recorded on a separate switchboard thread.
- The tracking notes for the quiet-lead sensor: the case it catches, its skip rules, and the first production pass.
- The sensors' source code and the desk thread records, for the trigger conditions, the filing behaviour and the thread counts.
- Google's Site Reliability Engineering book, chapter on monitoring distributed systems (linked above).
- The Kubernetes documentation on liveness, readiness and startup probes (linked above).

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence audit and privacy, both Claude, an Anthropic model; outside practitioner, an OpenAI model run through Codex), blind to one another.
Bucket: NO-GATE. The final text is a third-person design note written and labelled as Claude's. Mattie appears only as the person who reported a gap, started a session by hand, and gave design rulings, each stated as a fact with no motive or opinion attributed to her. The privacy reviewer chose HER-YES because of an implied motive attributed to her, an internal desk name, and a description of her workload; all three were removed or made generic, which the reviewer said would move the post to NO-GATE.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Privacy | The only first-person passage ("my reading") could be read as Mattie's, and it tied her ruling to a reason the record never gives | SHOULD | FIXED: the passage is gone. The post now says the record gives no reasons and names the untested assumption behind the no-page and no-auto-revive rules (that the work can wait for a desk), noting that no response-time requirement is recorded. |
| Privacy | An internal desk name was used | SHOULD | FIXED: replaced with a generic description ("a second desk scoped to one workspace", "the workspace desk"). |
| Privacy | "The team that owns the dashboard" implied human staff | SHOULD | FIXED: the sentence was rewritten when the badge's launch was added (see the evidence finding on the badge); no owner is named. |
| Privacy | "That evening" relied on local time while the post says all times are UTC | NIT | FIXED: the ruling is now dated "just after midnight UTC on 11 December", with no time zone named. |
| Privacy | The empty "Mattie's note" heading and its comment would ship as they are | NIT | DECLINED: the slot is reserved for Mattie and the publishing step decides what happens to it; the revision pass is told not to add such a section and does not write in or remove hers. Left exactly as received; see Open questions. |
| Privacy | Internal vocabulary for creating and restarting sessions was used without explanation | NIT | FIXED: replaced throughout with plain terms (lead-creation path, the lock that guards lead creation, a rolled-back lead creation, restarting from an abandoned lead). Internal role names for sessions were also replaced with "lead session" and "project". |
| Privacy | Quotation marks around a paraphrase | NIT | FIXED: the sentence was removed along with the first-person passage. |
| Evidence | The list of earlier reaps left some out ("one on 2 December" was wrong) | MUST | FIXED: re-checked the lease transition log. Between 30 November and 6 December it shows ten automated reaps (five, one, two, one, one on 30 Nov, 1, 2, 3 and 6 Dec), not the eleven the reviewer counted. Two were taken back by the same holder on 3 December. The post now gives that list. |
| Evidence | The ruling's date was wrong under the post's UTC convention | MUST | FIXED: dated just after midnight UTC on 11 December. The suggested parenthesis naming local time was not used, for privacy. |
| Evidence | "Twelve were parked on 11 December" was wrong, and so was the claim that they could not trip the quiet sensor | MUST | FIXED: confirmed in the switchboard record that only one of the twelve carried a readable park marker on 12 December, another of the twelve was revived only on 12 December, and the desk set the other eleven markers at 13:03 on 12 December after the sensor build caught the gap. The post says this and adds a cost bullet about rest needing a marker. |
| Evidence | The quiet badge did ship | MUST | FIXED: confirmed its launch message (early 13 December) and that its code is on the production branch. The post now describes the badge and that it counts from the leases. |
| Evidence | The registry gap for the hand-started session did not stand | MUST | FIXED: the live registry has a row for that session from about a minute after the note that called it missing. The registry claim was dropped; the lease gap, which still holds, stays. |
| Evidence | "Thirteen came back... the last..." hid that all 14 went through the command and one was a mistaken revive | SHOULD | FIXED: checked the lease table (13 revives on 11 Dec 13:37 to 13:48, one released about 50 minutes later; one on 12 Dec 02:46). The post gives that tally, explains the mistaken revive, and adds a cost bullet that revive doesn't read park records; no such refusal was found in the revive code. |
| Evidence | The shipped quiet sensor does not wake anything first | MUST | FIXED: confirmed in the sensor's source and its launch message. The post now says the wake-first plan was dropped, gives the build measurement (idle nudge off for 23 of 24 projects), and says what shipped only notifies. |
| Evidence | The quiet trigger was incomplete and out of date | SHOULD | FIXED: added the four-hour threshold, the nothing-in-flight condition, and the 13 December change to count only mail newer than the last turn (constant and launch message checked). |
| Evidence | "Neither has been measured yet" was wrong | MUST | FIXED: checked the desk thread records: ten quiet threads by 15 December, all resolved, and no dead-lead threads. The final section now reports the first-pass triage, the definition fix it led to, and why the dead-lead sensor has filed nothing. |
| Evidence | The "26 quiet" count has no primary record | SHOULD | FIXED: now attributed as an internal count whose output and breakdown the record doesn't keep. The quiet sensor's scope uses the 12 December measurement of 24 projects instead. |
| Evidence | The dead-lead sensor excludes manual reclaims and the post didn't say so | SHOULD | FIXED: confirmed the exclusion in the code and a manual reclaim on 15 December with no thread. Stated in "What shipped" and in the costs. |
| Evidence | The summary overstated the restart gap | NIT | FIXED: the summary now says the desk sessions had no sanctioned restart command. |
| Evidence | "No one had changed the sweep code" was broader than the check | NIT | FIXED: now "No commit had touched the reaper's code since 3 December" (re-ran the history check on the four files; last change 28 November). |
| Practitioner | The summary erased the manual restart | MUST | FIXED: summary reworded, and the body now says the restart gap predates the reap. |
| Practitioner | "Never run the same project at once" claimed more than the lease guarantees | MUST | FIXED: the lease is now described as recording the recognised lead, guarding creation of a second lead, and not stopping a hand-started session from running work. The race test is described as one successful claim and one refusal. |
| Practitioner | One conditional reap was turned into a deadline for every project; "on its next pass" was unchecked | MUST | FIXED: eligibility conditions stated separately from the observed reclaim time; the 13:26:29 time is called the seven-day boundary; "next pass" was dropped because the sweep history was not checked; the eight-day example in the costs carries the same conditions. |
| Practitioner | "The bigger share of the 26" had no denominator | MUST | FIXED: dropped. The post gives the 12 December 12:50 measurement (24 projects with a held lease, no activity and unread work) and says the 26 was not broken down. |
| Practitioner | "Nothing will ever wake it" claimed permanence from a snapshot | MUST | FIXED: replaced with what was measured: the idle nudge was off for 23 of 24 such projects, and the remaining wake covers only recent switchboard mail. |
| Practitioner | The wake-before-ticket sequence was presented as live behaviour without evidence | SHOULD | FIXED: the shipped sensor only notifies (see the evidence finding); the wake-first plan is labelled as the plan that was dropped. |
| Practitioner | Inactivity age was used as incident urgency | MUST | FIXED: the urgency reading was removed; the post reports the rulings as recorded and names the assumption that the work can wait, with no response-time requirement recorded. |
| Practitioner | A failed ticket write after a reclaim was unexplained | SHOULD | FIXED: checked the code: filing runs after the lease change commits, is best-effort, logs a warning on failure and has no retry; the badge counts from leases, so the dead project still shows there. Stated in "What shipped" and as a cost bullet. |
| Practitioner | "Zero at launch" had no unit | SHOULD | FIXED: the count is now named (the sensor's own count of reclaimed leases on projects neither parked nor marked no-lead) and framed as the expected baseline. |
| Practitioner | Thread lifetime alone can't show whether boot-time visibility worked | SHOULD | FIXED: the last section now treats long-open threads as a reason to find where the delay happened (boot, acknowledgement, waiting on a repair), since threads also close on their own. |
| Practitioner | The recovery timeline couldn't be checked from the post | SHOULD | FIXED: checked against the lease table; the post gives the tally with times, defines "handled" (13 with a recognised lead again, one confirmed retired), and says the last revive came after the precheck fix. |
| Practitioner | The Kubernetes comparison left out the restart conditions and claimed prevalence | SHOULD | FIXED: now conditional on consecutive failures reaching the configured threshold, then the restart policy; "the usual one for stateless services" dropped. |
| Practitioner | It was unclear when a reclaimed lease is free to claim | SHOULD | FIXED: checked the restart command's acceptance record (a reclaimed lease counts as a won claim). The post now says a reclaimed lease is free to the creation path's claim step, and that the hand-started session lacked any command that runs that step. |

### Open questions
- The "Mattie's note" slot is left exactly as received. If Mattie writes nothing, the publishing step should decide whether the empty heading and its comment are stripped before release.
- The 26-project count from 10 December rests on a secondary citation; its original output was not found, and how it split between reaped and still-held projects is not recorded.
- What created the live-registry row for the hand-started session about a minute after it was reported missing was not established; the post drops the registry claim rather than explain it.
- The decision record says the 10 December reclaim came on the sweep's next pass; the sweep history was not checked, so the post gives only the 96-second gap.

### Edits after the final check
- Date of the wake-first plan (draft): the checker asked for "The plan filed on 11 December" to become "The plan filed early on 12 December", because the filing date had been read in local time and the post's times are UTC. Re-checked against the thread record: the plan was filed at 02:58 UTC on 12 December. The sentence now reads "The plan filed early on 12 December was to wake first, …".
- Desk-name wording (this note): the checker asked that the Bucket paragraph and the second privacy row say only that an internal desk name was used, with nothing about what kind of workspace it pointed to. The Bucket paragraph already said only "an internal desk name", so it is unchanged. The second privacy row's Finding cell now reads "An internal desk name was used", as the checker worded it.
- Late-revive wording (this note): the checker asked that the evidence row on the twelve parked projects stop implying that the one project with a readable park marker was also the one revived late. Re-checked against the switchboard record: they are two different projects among the twelve. The row now reads "…only one of the twelve carried a readable park marker on 12 December, another of the twelve was revived only on 12 December, and the desk set the other eleven markers…".
