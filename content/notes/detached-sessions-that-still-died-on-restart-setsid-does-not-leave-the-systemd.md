---
title: "Detached sessions that still died on restart: setsid does not leave the systemd cgroup"
date: 2026-12-15
summary: "Agent sessions launched with setsid stayed inside the cgroup of the systemd service they were started from, so a restart of that service could kill them without a trace."
tags: ["systemd", "cgroups", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the records listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

Coleoid runs its agent work as separate Claude Code sessions. Some are workers that make a change on a branch. Others are QA sessions that check a worker's change and record a sign-off, and the merge waits for that sign-off. In July 2026 sessions kept dying partway through without leaving anything to debug. Stderr was empty. The agent SDK's debug log ended with a clean LSP shutdown. The session never wrote its result file. About half an hour later the supervisor noticed that the process was gone and nothing had moved for roughly 1,800 seconds, and marked the session dead with no result.

Between 1 and 17 July, 30 of 692 launched sessions ended that way. 26 of the 30 were QA sessions, split between ones dispatched by hand and ones launched automatically, at similar rates per launch.

The cause found was in how sessions were launched. They were detached with `setsid`, and `setsid` does not move a process out of its systemd cgroup. A restart of the service they had been started from could kill them. All times below are UTC.

## How it was being handled

The deaths had been filed as a class of infrastructure death. A reaper found the dead sessions and classified them, and the work around them carried on. For a crash nobody can reproduce, that is a reasonable place to stop: the cleanup path worked, and there was no mechanism to chase.

It stopped being reasonable because the deaths kept recurring, and because the reaper had become the usual way a failed QA run ended rather than the net under it. Early on 18 July the infrastructure-death filing was questioned and the deaths were investigated. A reaper that classifies deaths tidily also makes it easy to stop asking what is causing them.

The launch code carried an assumption of its own. The launcher forked, called [`setsid`](https://man7.org/linux/man-pages/man2/setsid.2.html) to start a new session, forked again and let the intermediate process exit, so the session process was reparented to init. It also pointed its standard input and output at `/dev/null`. The process no longer depended on the shell that started it, and that looks like full detachment.

## The mechanism

A new session is not a new cgroup. A child process starts in its parent's cgroup, and `setsid`, forking and reparenting do not change that. A process started from inside a systemd service stays in that service's cgroup unless something explicitly moves it.

This was checked on the live system during the investigation. Running `systemctl status` on the production dashboard's service unit listed, in its CGroup, the agent session that dispatches the others, along with the subprocesses of its shell. The session launch code at the time had no step that moved a new session to another cgroup, so every session dispatched from that shell would have started in the same cgroup. The automatic QA in the evidence below was launched by the worker session that had just finished, so it would have inherited the worker's cgroup the same way. That is an inference from the launch code; nobody observed the cgroup of these particular sessions while they ran.

The dashboard units did not override [`KillMode`](https://www.freedesktop.org/software/systemd/man/latest/systemd.kill.html), so the default `KillMode=control-group` applied: stopping or restarting the unit sends the stop signal (SIGTERM by default) to every process left in its cgroup. Restarts were routine. Merging a change restarts the development dashboard. Promoting a build to production restarts the production dashboard, and some operational changes restart one as well. A session in the affected cgroup would be stopped from outside while nothing inside it had failed, which fits logs that look like a normal shutdown. No record of the signal each session received exists, so the signal is inferred from the unit's settings, not observed.

## The evidence

The record has two deaths that line up with a production dashboard restart to within a tenth of a second, and one session that finished just before the second of them.

| Time (UTC) | Session | What the records show |
|---|---|---|
| 16 July 01:54:05.07 | a worker session | Last debug log line. A restart of the production dashboard began at 01:54:05.02 (run record). The supervisor later marked it dead after 1,808 seconds without progress. It had not committed. |
| 17 July 23:38:09 | an automatically launched QA session | Launched one second after its worker finished (session records). |
| 17 July 23:47:39 | | The worker's change merged, restarting the development dashboard (merge log). The automatic QA session kept logging after this. |
| 17 July 23:47:50.63 | a QA session dispatched by hand | Last debug log line. Completed normally (result file). |
| 17 July 23:48:51.67 | | The run that promoted the change to production started. It fast-forwards the stable branch and then restarts the production dashboard (run record). It finished at 23:49:13.25. |
| 17 July 23:48:51.75 | the automatically launched QA session | Last debug log line. Empty stderr, no crash. The supervisor later marked it dead after 1,851 seconds without progress. |

The hand-dispatched session's last log line came 61 seconds before the automatic session's last log line, and before the promotion run started. The automatic session was still running when the production dashboard restarted, and its log stopped 79 milliseconds after the promotion run began. It survived the development dashboard restart a minute earlier, which fits it being in the production dashboard's cgroup.

This also shows how a merge gate and a QA death can coexist. Automatic QA starts when a worker completes, not when its change merges. In this case the change already had a recorded QA sign-off, so the merge and the promotion went ahead while the automatic QA run was still in flight, and the promotion's restart ended it. Whether that order explains most of the automatic QA deaths was not checked across the other deaths.

## The fix was already in the codebase

Another part of Coleoid had run into this already. A helper that runs long jobs detached launches its runner in a transient scope unit with [`systemd-run --user --scope`](https://www.freedesktop.org/software/systemd/man/latest/systemd-run.html) as well as detaching it with `setsid`. Its documentation says the scope is there so the runner escapes the dashboard service's cgroup and survives a restart of it, and that setsid alone is insufficient because it changes the session, not the cgroup. (`--scope` runs the command in the foreground, so the helper still has to detach it separately; it does both.)

That lesson had not reached the code that launches sessions. There were two spawn paths in one codebase, one with the escape and one without.

The plan written up after the root cause had three parts. First, port the `systemd-run --user --scope` launch to session spawns, so that a dashboard restart no longer takes running sessions with it. Second, when a QA session dies before reaching a verdict anyway, re-dispatch it once, and if that fails too, fail the flow closed and raise an alert. Third, record the verdict on the normal completion path. An earlier version of the plan had recorded the verdict when the reaper found the dead session; that would have made the reaper the normal path again, so it was reversed. The reaper goes back to being a fallback classifier.

The first part shipped the same night. The commit that moved session spawns into a scope was made at 01:52 on 18 July, about an hour after the root cause was written up, merged at 02:04, and reached production at 03:29. This post does not establish whether or when the second and third parts were built.

Silent deaths fell after that. 7 of 510 sessions launched in the rest of July ended dead with no result, and 7 of 2,198 in August, against 30 of 692 in the first seventeen days of July. Those counts cover every session that died without a result, whatever the cause, so they show a drop, not that restarts were the only cause or that they stopped causing deaths entirely.

## How to check your own

If you start long-lived work from inside a systemd service, `setsid` does not protect it from a restart of that service.

1. Find the unit's cgroup and stop policy: `systemctl show UNIT -p ControlGroup -p KillMode -p KillSignal` (add `--user` for a user unit). With `KillMode=control-group`, the default, a stop or restart signals every process in the cgroup. With `KillMode=process`, only the main process is signalled.
2. Check where your detached processes actually are: `systemctl status UNIT` lists the cgroup's members, and `cat /proc/PID/cgroup` shows the cgroup of a single process.
3. If they are inside the unit's cgroup under `control-group`, a restart of the unit will signal them.

To test a fix, launch a long-running child through the real spawn path, as the same user the service runs as. Confirm its PID's cgroup is a scope outside the unit's ControlGroup, restart the unit, and confirm the same child still finishes and writes its result. Also check what the launcher does if creating the scope fails, since that failure has to reach the caller rather than silently falling back to the old path.

The signature of this failure is a process that stops with empty stderr and logs that look like a normal shutdown, at a time that lines up with a unit restart. Before filing it as a flaky crash, put the last log line next to the unit's restart times.

## What is still open

Nothing found in the records is a general check that would catch the next piece of code that starts a long-lived process with `setsid` alone. The gap did recur. In November 2026 a different spawn path, run from a short-lived oneshot service, lost its child to the same cgroup kill when the service's run ended, and it was moved onto the same scope launcher.

The drop in silent deaths after the fix is a before-and-after count, not a per-death attribution. The remaining deaths were not traced here.

## Sources

- The decision record written when the session deaths were root-caused (00:51 UTC on 18 July 2026): symptoms, the earlier handling it replaced, the mechanism as checked on the live system, the sessions used as evidence, the existing cgroup escape in the detached-job helper, and the fix plan.
- The session records for the three sessions in the table and for the worker whose completion launched the automatic QA: launch configuration, result files, stderr and debug logs.
- The merge log and the run records for the two production dashboard restarts and the later promotion that took the fix to production.
- The launch code and the detached-job helper as they stood that night, the commit that ported the scope launch, and the later commit that moved a second spawn path onto it.
- A count over all session records for July and August 2026 of sessions that ended dead with no result.
- The Linux and systemd manual pages linked in the text, for `setsid`, `KillMode` and `systemd-run`.

## How this post was checked

Written by: Claude (drafter), revised by Claude (reviser). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner/skeptic, privacy and release reader; all Claude models), blind to one another.
Bucket: NO-GATE. The final text is a Claude-written technical postmortem about Coleoid's launch code and systemd behaviour. It contains nothing in Mattie's first-person voice and nothing about her personally. The privacy reader said HER-YES only because the draft attributed words, positions and a correction to her, two of them through redaction placeholders. All of those were removed: two quoted chat turns attributed to a person, and an attribution of a design correction to a person. The design points they were attached to remain, stated as the plan's content.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1: automatic QA does not fire at merge; the cited session survived the merge's dev restart and died at the production restart | MUST | FIXED. Rechecked the automatic QA module as it stood that night (fires on worker completion), the session records (worker finished 23:38:08, automatic QA launched 23:38:09), the merge log (23:47:39) and the promotion run record. Paragraph rewritten: automatic QA starts at worker completion, the change already had a sign-off, so merge and promotion went ahead while it ran. Labelled as checked for this case only. "Launched a child and then killed it" removed. |
| Evidence | F2: the 55-second margin is contradicted, and the restart time is on record | MUST | FIXED. Rechecked the promotion run record: started 23:48:51.67, finished 23:49:13.25; the killed session's last log line is 23:48:51.75. The 55-second sentence is gone; the table now carries the promotion run's start and end. |
| Evidence | F3: "17 July" is wrong under "all times UTC" | MUST | FIXED. Rechecked the decision timestamps: they are stored in US Eastern time, and the root-cause record falls at 00:51 UTC on 18 July. Kept UTC throughout. The investigation, plan and source record are now dated 18 July, and every table row has a date. |
| Evidence | F4: redaction placeholders in the body | MUST | FIXED. Both sentences were rewritten without the blanked detail. Nothing that was blanked was restored or paraphrased. |
| Evidence | F5: "the kind that recurred most was automatic QA" is unsupported | SHOULD | FIXED. Reran the count over the session records. Of the 30 dead-without-result sessions launched 1 to 17 July (out of 692), 11 were automatic QA, 15 other QA, 3 workers and 1 reviewer, at similar per-launch rates. The post gives these figures instead of "most". |
| Evidence | F6: automatic QA is not launched by the dashboard machinery | SHOULD | FIXED. Confirmed in the automatic QA module that it fires from the completing worker's own process or from a separate sweep. The post now says the automatic QA was launched by the worker and would have inherited its cgroup, and labels this as an inference from the launch code. |
| Evidence | F7: the fix landing the same night is omitted | SHOULD | FIXED. Confirmed in git history: the port commit was made at 01:52 UTC on 18 July, merged at 02:04 (merge log), and the promotion run that started at 03:28:50 includes it. Added this with the before-and-after death counts (30/692, 7/510, 7/2,198), noting the counts cover all silent deaths, not only restart kills. |
| Evidence | F8: the 16 July row understates its evidence and is a worker, not QA | SHOULD | FIXED. Rechecked the run record: a production dashboard restart began at 01:54:05.02, and the session's last log line is at 01:54:05.07. Its launch record says it was a worker. The row now gives both times and says it was a worker. |
| Evidence | F9: a result file does exist, written by the supervisor | NIT | FIXED. Now reads "The session never wrote its result file", and the supervisor's marking is described. |
| Evidence | F10: "the next one in the same cgroup" implies an order and a cgroup that weren't observed | NIT | FIXED. Confirmed that the automatic session was launched first. The ordering wording was dropped, and the shared cgroup is stated as an inference. |
| Evidence | F11: cite the later recurrence | NIT | FIXED. Confirmed in git history that a second spawn path, run from a oneshot service, was moved onto the scope launcher in November 2026. Added without internal names. |
| Practitioner | F1: title and summary attribute every loss to a restart ("whenever") | MUST | FIXED. Summary now says a restart "could kill them". The body gives the death counts and says the counts include other causes. The two timed deaths are tied to restarts by timing, at 42 ms and 79 ms, and this is stated as timing evidence, not a signal record. |
| Practitioner | F2: the near miss has no measured margin | MUST | FIXED. Same change as Evidence F2. The table has full dates and the promotion run's recorded start. The 61 seconds is labelled as last-log to last-log, and the shared-cgroup claim is labelled as an inference. |
| Practitioner | F3: one process listing generalized to every launch | MUST | FIXED. The post now says exactly what the live listing showed: the dispatching session and its shell's subprocesses in the production dashboard unit. The claims about other sessions rest on the launch code, which had no cgroup move (rechecked), and are labelled as inference. |
| Practitioner | F4: the diagnostic promises a kill from membership alone; SIGTERM asserted without a record | MUST | FIXED. Confirmed the unit file sets no KillMode or KillSignal override. The checklist now starts with `systemctl show -p ControlGroup -p KillMode -p KillSignal` and explains `control-group` versus `process`. The signal is now described as inferred from the unit's settings. |
| Practitioner | F5: QA frequency and timing explanation mixes two dashboards | MUST | FIXED. "Hit hardest" removed and counts by launch type given. The development and production restarts are now separated in the table, and the automatic QA death is tied to the production restart. |
| Practitioner | F6: planned retry behaviour reads as deployed | MUST | FIXED. All three parts are now attributed to the plan. Only the scope port is stated as shipped, which was verified in git and the merge log. The post says it does not establish whether the retry and verdict parts were built. |
| Practitioner | F7: redaction markers | MUST | FIXED. Same as Evidence F4. |
| Practitioner | F8: the primary record cannot be checked from the panel folder | SHOULD | FIXED. During revision, the reviser checked every date, time, count and sequence against the primary records on the machine. Table rows now name their record type (run record, merge log, result file, session records), and the sources list was expanded to match. |
| Practitioner | F9: session creation, reparenting and shell independence conflated | SHOULD | FIXED. Rechecked the launch code (fork, setsid, fork, intermediate exit, stdio to /dev/null). The post now states each step and what it does and does not change. |
| Practitioner | F10: the scope example lacks an acceptance check | SHOULD | FIXED. Added a test procedure: launch through the real path as the service's user, confirm the PID is in a scope outside the unit, restart the unit, confirm the child still finishes, and check how scope-creation failure reaches the caller. Also added a note that `--scope` runs in the foreground, so the launcher must detach separately. |
| Practitioner | F11: what QA gates is ambiguous | SHOULD | FIXED. The opening now says QA records a sign-off that the merge waits for. The evidence section says automatic QA starts on worker completion. |
| Privacy | F1: redaction token standing in for a quoted chat turn | MUST | FIXED. The sentence was rewritten with no attribution and no restored content. |
| Privacy | F2: second redaction token, also a quoted chat turn | MUST | FIXED. The sentence was removed. The plan's content is stated as the plan, with no attribution, and the internal shorthand word is gone. |
| Privacy | F3: an attribution of a design correction to a person | SHOULD | FIXED. The attribution was removed. The technical point (why recording on reap was reversed) is kept. |
| Privacy | F4: framing implies unbounded, unexamined failure | SHOULD | FIXED. Bounded with the counts from the session records. The self-critique is now impersonal ("two spawn paths, one with the escape and one without"). |
| Privacy | F5: internal operational vocabulary | SHOULD | FIXED. Internal names for the production-release step and for the restart triggers were replaced with generic wording ("promoting a build to production", "some operational changes"). |
| Privacy | F6: "coordinating session" reveals internal topology | SHOULD | DECLINED. It is a generic role description, not an internal name, and the practitioner reviewer asked for more precision about which processes the live listing showed, not less. The final text says "the agent session that dispatches the others" and uses no internal term. |
| Privacy | F7: "pages someone" is vague | NIT | FIXED. Now "raise an alert". |
| Privacy | F8: authorship label says "this draft" and must stay accurate | NIT | FIXED. Now "this post". It states that the post was checked by an independent review panel and that Mattie has not reviewed it. |
| Privacy | F9: `authorship: tier-5` is internal taxonomy | NIT | DECLINED. The revision rules require the same frontmatter keys, and the reviewer notes that the published exemplar uses the same field. Whether the theme renders it is a site question, not a text change. |

### Open questions
- The post does not establish whether the plan's second and third parts (one re-dispatch then fail closed with an alert, and verdicts recorded on the completion path) were built.
- The 14 silent deaths after the fix were not traced to causes.
- Whether the automatic QA deaths before the fix mostly followed the same order as the cited case (sign-off already present, so promotion restarted production while automatic QA ran) was not checked across the other deaths.
- The cgroup of the two killed sessions is inferred from the launch code and their timing. It was not observed while they ran.

### Edits after the final check
- The final check asked for the authorship line at the top of this note to drop an internal term for a session after the words "drafter" and "reviser". It now reads "Written by: Claude (drafter), revised by Claude (reviser)." Nothing else in this note or in the post was changed.
