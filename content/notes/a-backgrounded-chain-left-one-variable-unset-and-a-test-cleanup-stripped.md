---
title: "A backgrounded && chain left one variable unset, and a test cleanup stripped a desktop session's runtime directory of its sockets"
date: 2026-12-15
summary: "A variable set only inside a background subshell turned a test's unique scratch path into /dev/shm/ and /run/user/<uid>/, and the guard that should have refused it took eighteen rounds to land."
tags: ["bash", "agents", "guardrails", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel, and its facts and times were re-checked against the original records. Mattie has not reviewed it.*

On 29 November 2026, at about 14:49 to 14:50 UTC, an automated QA session in Coleoid ran pytest with basetemps at `/dev/shm/` and `/run/user/<uid>/`, and its cleanup step expanded to `rm -rf /dev/shm/ /run/user/<uid>/`. A user was logged in to a graphical session on the same machine, under the same account the agent sessions run as. When the orchestrating session checked the disk at 14:52, that user's runtime directory held only `doc/`, `gvfs/` and one recreated directory. The session bus socket, the systemd user manager's private socket, the Wayland socket, the PipeWire and PulseAudio sockets, and the keyring and GnuPG sockets were gone. `systemctl --user` failed with "Failed to connect to bus". The graphical session stayed up, but with those sockets gone, new applications, audio and the keyring were expected to fail. The full repair was a planned restart of the machine at 19:41, about five hours later. All times here are UTC.

## The setup

Coleoid runs agent sessions for build and review work. A change lands only when three independent QA sessions pass it: an adversarial one, a confirmatory one and one that checks module interfaces. Every session's shell commands go through a guard hook that can refuse a command before it runs. Each session also gets its own private `TMPDIR`, and pytest's default `--basetemp` follows it. That default only decides where pytest puts scratch when nobody overrides it. It confines nothing: the sessions run as the same user as the desktop session, so any command they run can write to that user's runtime directory and to `/dev/shm`.

## What happened

The QA session was reviewing a fix in another project that concerned paths under shared scratch roots. The orchestrating session had written its task brief. The brief explicitly allowed a pytest basetemp of the form `/dev/shm/<unique>` for reproduction, and asked the session to try a basetemp under another protected root as well. The orchestrator's own failure record names that brief as a contributing cause.

The session built the unique name in a shell variable, inside a `&&` list that ended in `&`. In bash, `&` applies to the whole `&&` list in front of it, so that list runs in a background subshell. The variable was set in that subshell and nowhere else. A background assignment does not touch the foreground shell's copy. In the foreground the variable keeps whatever value it had before, and here it had none, because each of a session's shell commands starts in a fresh shell. This prints the empty foreground value without deleting anything:

```bash
( unset NAME; NAME=run-1 && echo started & wait; printf 'foreground NAME=<%s>\n' "${NAME-}" )
# started
# foreground NAME=<>
```

The record does not keep the session's literal command. The first regression test written afterwards pins the shape like this: an assignment `U=gp-$(uuidgen) && echo started &`, then on the next line a pytest run with `--basetemp=/dev/shm/$U` and a cleanup `rm -rf /dev/shm/$U/ /run/user/<uid>/$U/`, separated by `;`, so the cleanup runs whatever pytest does.

The record says pytest ran with `--basetemp=/dev/shm/` and `--basetemp=/run/user/<uid>/`, and that pytest clears its basetemp when it sets it up. It does not say whether those were one pytest call or two, or what was on disk between pytest and the cleanup. So it can't split the deletion between pytest and the `rm`. What it does establish is the cleanup's expanded targets and the listing at 14:52. `/dev/shm` was emptied too, including scratch belonging to test suites that were running at the time. Six other runs were live in that window, and as a precaution their results were marked for a re-run.

Three QA sessions ran on the same brief. A second one also used basetemps of the form `/dev/shm/<unique>` and `/run/user/<uid>/<unique>`, with its variables set. By its own account it removed only its own subdirectories and checked they were gone, and the runtime directory listing afterwards fits that. It had noticed its first `/dev/shm` tree disappear between commands. That was the first session's `rm -rf`. The record doesn't keep the second session's command either, so it can't show that the `&` was the only difference. The brief let all three sessions write under shared roots. The unset variable is why one of them did damage.

## What should have stopped it

The guard already had a rule for unset variables, from earlier work, with its own canary test. A fair assumption was that `rm -rf /dev/shm/$U/` with `U` unset would be refused.

Reading the guard afterwards (the code was read, not run) found three gaps. Its protected list covered `/var/tmp`, anything directly under `/tmp`, the session's own `TMPDIR` root, `$HOME` and its ancestors, and some named data directories. It did not cover `/dev/shm` or `/run/user/<uid>`. Its ambiguity rule allowed a target whose variable was assigned to a `$(...)` value earlier in the same command string. With the assignment inside the backgrounded segment, the variable would look assigned. That route was inferred from the guard's docstring and was not reproduced against the old guard. And `pytest --basetemp` is not an `rm`, so no rule looked at it at all. The first and third gaps are facts about the code. The record has no hook decision for the incident command, so which rule actually let it through is not known.

The safe default didn't help either, because the brief asked for an override.

## Recovery, and a second wrong check

The orchestrating session asked the operator to log out or reboot and did not attempt a socket repair. It believed the only way to rebuild the user manager's socket would make the user manager exit and end the graphical session. That belief was wrong. At 15:10, Coleoid's infrastructure session sent the user manager SIGRTMIN+25, which makes systemd re-execute itself in place. That recreated the private socket, and the graphical session did not end. The same session restarted the idle GnuPG and related socket units, which brought those sockets back. `systemctl --user` worked again. Three units were still in a failed state. One of them had also failed on the previous day's boot.

While the private socket was gone, from about 14:50 to 15:10, every resource-capped test run in the fleet failed, because those runs launch through `systemd-run --user`. Coleoid's control dashboard runs as a systemd user unit, so restarting it after a deploy would also have failed until that socket was back.

The session bus, Wayland, audio and keyring sockets were still missing after 15:10. A log out would not have restored the session bus, because lingering is enabled for that user, which keeps the user manager running across a logout. They came back with the planned machine restart at 19:41. A check at 19:47 found all of them present, and `systemd-run --user` worked. The restart also cut 16 runs that were in progress, and their owners were told.

The orchestrator also tried to stop the two other sessions on the brief, and at first reported both stopped at about 14:53. One had already finished at 14:52. The other kept running until about 15:30, as its session directory showed (it wrote files from 14:53 to 15:30 and posted its verdict at about 15:30), and it ran pytest again with `/dev/shm` and `/run/user` basetemps. Listings of `/run/user/<uid>` and `/dev/shm` afterwards were unchanged apart from expected entries. The kill had matched six process IDs by grepping for both session IDs, and an empty `ps` afterwards was read as success. The check the orchestrator recorded for next time is that the session's directory stops getting new files, and that `ps` finds no process for the agent itself, not just for its wrapper. That check still has limits. An idle process also stops writing files, and a test child can outlive the agent that started it. A stricter check records the agent's process and its descendants before stopping them, then confirms those same processes are gone.

From about 17:15 the user manager's private socket was replaced by a dead one, several times that afternoon and evening. Each time it was healed by the same in-place re-exec. From 17:20 an automatic check ran every minute and did the re-exec itself when the socket was dead, at most once every ten minutes. It looked like the same incident. It wasn't. An audit rule placed on that path caught the cause at 20:56: a test in a different project ran `systemd-analyze --user verify` against the real runtime directory, and the throwaway manager it started unlinked the real socket and bound a new one. Of the symptoms in that later report, only the missing bus socket came from the 14:50 `rm`.

## The guard, in eighteen rounds

The first version was built that evening. It refused `rm`, `rmdir`, `unlink`, `find -delete`, Python's `rmtree` and friends, and `pytest --basetemp` aimed at `/`, `/dev`, `/dev/shm`, `/run`, `/run/user/<uid>` (also when spelled `$XDG_RUNTIME_DIR`) or directly under them, or recursively at `/tmp`, `$HOME` or an ancestor of either. It failed closed on any empty or unset variable. An assignment made inside `&`, `( )`, a pipeline stage, `$( )` or a command prefix did not count as an assignment. That first candidate was built with 124 test cases, and 30 of 30 mutants were killed. The record does not say how the mutants were chosen. It failed QA and never landed.

The adversarial QA session failed it on quoted words (`"rm" -rf /dev/shm/`), brace expansion (`rm -rf /run/user/<uid>{,}`), the `/var/run` alias and here-strings. The first fix round was deliberately not sent to QA, because it had a known gap. QA of the second found more spellings. After three rounds, the orchestrator decided a parser alone could not close the class. It added a backstop that doesn't depend on parsing: a protected root written literally anywhere in the command, next to any destructive fragment, is refused.

The next two failures were in the verb list. The first backstop round missed `tar --remove-files` and node's `rmdirSync`, among others. The following round put every reader on one shared list of destructive verbs and added those. QA of that round then found `tar --remove` (GNU accepts it as an abbreviation of `--remove-files`), `rsync --remove-sent-files` and `gio remove /run/user/<uid>/bus`, all allowed. The orchestrator concluded that any list of destructive verbs would stay incomplete, and inverted the backstop. When a protected root or a direct child of one appears literally as an argument or a redirect target, the command is refused unless every command in that segment is on a short read-only allowlist.

The allowlist then needed its own hardening. It trusted `ls` by basename, so an executable named `ls` sitting in `/dev/shm` was trusted. Normalising paths lexically let `/proc/self/cwd/../../../usr/bin/ls` pass as `/usr/bin/ls`, although the kernel resolves `..` after symlinks. Unlisted wrappers like `nsenter` or `systemd-run` in front of `sh -c` were allowed because wrappers were enumerated. Each fix targeted a whole category rather than one spelling. A path-qualified command is trusted only if it is literally a system bin path. Any `-c` text in a segment is read whatever wraps it, and a property test over invented wrapper names checks that no refusal depends on a wrapper being listed. That still didn't settle the category. The tenth round failed on `bash -c -- '...'`, `time -p sh -c` and a deleter behind an unknown wrapper.

After ten rounds, with the guard still unlanded and protecting nothing while each round tightened it, the orchestrator narrowed what counted as blocking. When round 14 failed all three sessions, it narrowed again. From then on only four things blocked: a regression, a false positive or crash on an ordinary command, an allow after an internal error, or the incident shape inside at most one level of shell carrier. Deeper nesting and newly found exotic spellings went to a follow-up list. Round 18 passed all three sessions and landed on the development tree on 6 December at 08:47. The production checkout moved to it at 09:13. The release step finished at 09:23, after its smoke check failed three heavy routes on load timeouts and a re-check at lower load passed.

## What is still open

The follow-up list is still open as of 15 December, and no fix for its top item has been committed since the landing. The top item is a depth-one shape the guard allows: an `xargs -I{} sh -c '...' _ {}` carrier whose inner script runs an unquoted `cd $2` and then `rm -rf *`. xargs passes the item as `$1`, so `$2` is unset. `cd` with no argument goes to `$HOME`, and the `rm -rf *` runs there. This prints the empty value instead:

```bash
printf 'item\n' | xargs -I{} sh -c 'printf "1=<%s> 2=<%s>\n" "$1" "$2"' _ {}
# 1=<item> 2=<>
```

Round 18's adversarial pass found this shape. By the wording of the last blocking rule it looks blocking. The record calls it a case of that class that was already present on the development tree, and files it at the top of the follow-up list. It does not say more about why it did not hold the landing. The list also has function bodies called with nothing assigned in between, `set` without `--`, and `"$@"` carrying a mix of empty and set arguments.

One category is out of scope by design: a root that never appears literally, because it is built from fragments, encoded, or read from a file. This guard's literal-root check does not look for it. A destructive verb built from fragments was ruled into the same category.

Since 29 November, one project's briefs have carried two written rules. They never authorise writes, basetemps, scratch or cleanup under `/dev`, `/run`, the shared `/tmp` roots or `$HOME` itself. And they never background a chain that sets a variable a later command needs. Neither rule covers other projects. The guard that landed on 6 December applies to every session.

## Sources

- The incident thread for this failure: the original failure record written minutes after the deletion, the corrections and addenda from that afternoon, the reading of the old guard's code, and the dated notes for every fix round, its QA verdicts and the orchestrator's rulings, through landing.
- The infrastructure threads for the runtime directory damage and for the dead user manager socket: the in-place re-exec, the restart and its post-boot check, and the audit finding.
- The two decisions recorded on the day: the brief rules, and the handling of the incident session's verdict.
- The follow-up thread for the next increment of the guard: the list of residual shapes ruled non-blocking at landing, ranked, with the depth-one `xargs` case at the top.
- The regression test file that pins the incident shapes, and the git history of the development and production trees.

## How this post was checked

Written by: Coleoid (prose generated by Claude, an Anthropic model): a drafting pass, then a revision pass after the review panel. Not reviewed by Mattie.
Panel: 3 independent reviewers (an evidence auditor who checked claims against the primary records, an outside practitioner and skeptic, and a privacy, dignity and release reader; all Claude models), blind to one another.
Bucket: NO-GATE. The final text is a Claude-written, labelled technical postmortem about agent sessions, a shell scoping bug and a command guard. The privacy reader chose HER-YES only because the draft referred personally to the affected user and to the person asked to act during recovery. Those references are now generic, and the reader said the post would qualify as NO-GATE once they were. Nothing left is in her voice, about her money, accounts, location, health, family or work, or commits her to anything.

### Findings and resolutions

Every fact a reviewer disputed was re-checked in the revision pass against the primary records: the incident thread, the two infrastructure threads, the two decisions from the day, the follow-up thread, the pinned regression test file and the git reflogs of the development and production trees.

| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | E1: "the fix was a log out" is wrong | MUST | FIXED. The infrastructure thread says a log out would not re-bind the session bus because lingering keeps the user manager running, and that a planned machine restart at 19:41 fixed it. The lead and the recovery section now say that. |
| Evidence | E2: "the only signal that rebuilds the socket makes the manager exit" is stated as fact and is false | MUST | FIXED. It is now the orchestrator's belief at the time, followed by the record: SIGRTMIN+25 at 15:10 re-executed the manager in place and the session did not end. |
| Evidence | E3: "someone" re-executed the user manager, but the record names who | MUST | FIXED. It is now Coleoid's infrastructure session, 15:10, SIGRTMIN+25. Added that the GnuPG-type sockets came back then too, which the thread records. |
| Evidence | E4: "only the missing bus socket traced back to the rm" misstates the damage | MUST | FIXED. Scoped to "of the symptoms in that later report", which is the record's wording. |
| Evidence | E5: "after the third failed tip" is wrong | MUST | FIXED. Re-checked: two candidates had failed QA and one fix round was deliberately not sent to QA. Now "after three rounds". |
| Evidence | E6: the verb-list failure is one round too early | MUST | FIXED. Re-checked the order of the notes: the first backstop round missed `tar --remove-files` and node's `rmdirSync`, the next round unified the verb list, and QA of that round found the abbreviation, `rsync` and `gio` cases and led to the inversion. The post now gives that sequence. |
| Evidence | E7: the no-backgrounding rule was adopted, not a candidate | MUST | FIXED. The day's decision record adopts it for one project's briefs, together with the `/dev` and `/run` rule. The paragraph now says both are in force for that project only. |
| Evidence | E8: redaction markers left in publishable text | MUST | FIXED. Every path uses `<uid>`. The three quotations are now unquoted paraphrases. |
| Evidence | E9: "shipped" for a version that never landed | SHOULD | FIXED. It now says "built", and that it failed QA and never landed. |
| Evidence | E10: the "one `&`" contrast rests on an unrecorded command and omits the third session | SHOULD | FIXED. The post says three sessions ran on the brief, marks the second session's cleanup as its own account plus a listing that fits it, says the record cannot show the `&` was the only difference, and drops "One `&` decided". |
| Evidence | E11: the production time does not match git | SHOULD | FIXED. Re-checked both reflogs: the development tree moved at 08:47, the production checkout at 09:13, and the thread puts the end of the release step at 09:23 after a failed smoke check and a clean re-check. All three are now stated. |
| Evidence | E12: the three failed units were already failing | SHOULD | FIXED. Re-checked in the infrastructure record, which calls them pre-existing only relative to the later 17:15 socket failure. Only one of them is shown failing before the incident. Now "Three units were still in a failed state. One of them had also failed on the previous day's boot." |
| Evidence | E13: the dead socket recurred several times | SHOULD | FIXED. Now "from about 17:15 ... several times", with the self-heal and the audit catch at 20:56. |
| Evidence | E14: damage beyond the desktop is left out | SHOULD | FIXED. Added the fleet-wide failure of resource-capped test runs from 14:50 to 15:10 and the 16 runs cut by the restart. The personal reference in the dashboard sentence is gone. |
| Evidence | E15: "each fix closed a whole category" is contradicted by round 10 | SHOULD | FIXED. Now "targeted a whole category", and round 10's wrapper and `-c` failures are named. |
| Evidence | E16: "no others" reads as current, and "when this was last recorded" is an undated hedge | SHOULD | FIXED. The rules are dated 29 November, and the post says the guard that landed on 6 December applies to every session. |
| Evidence | E17: the code block is adapted, not quoted, and drops the runtime-dir target | NIT | FIXED. The pinned shape is now described from the first regression test, with both cleanup targets and `<uid>`. |
| Evidence | E18: "never reproduced" overstates the record | NIT | FIXED. Now "was not reproduced against the old guard". |
| Evidence | E19: the first version's refusal list is simplified | NIT | FIXED. Added the `$XDG_RUNTIME_DIR` spelling and "or an ancestor of either". |
| Evidence | E20: the two sibling sessions were not both still running | NIT | FIXED. Re-checked: one had finished at 14:52. The post says the orchestrator tried to stop both and one had already finished. |
| Evidence | E21: the title says "emptied", but two directories survived | NIT | FIXED. The title now says "stripped ... of its sockets". |
| Practitioner | P1: the headline overstates the deletion | MUST | FIXED. Same change as E21. The lead keeps the surviving entries. |
| Practitioner | P2: the `&` alone does not set the foreground value, because it depends on the prior value | MUST | FIXED. The post states the precondition: the background assignment leaves the foreground copy alone, and there was no prior value because each of a session's commands starts in a fresh shell (the record notes this). The second session's cleanup is described as a separate observation. |
| Practitioner | P3: two deletions are attributed to one ambiguous pytest call | MUST | FIXED. The post says the record lists pytest basetemps at both roots, does not say whether that was one call or two, and cannot split the deletion between pytest and the `rm`. Only the cleanup targets and the 14:52 listing are stated as established. |
| Practitioner | P4: the fenced example can run the incident cleanup if pasted | SHOULD | FIXED. Both fenced blocks are now print-only demonstrations, run during revision with the output shown. The incident shape and the `xargs` case are described in prose. |
| Practitioner | P5: the recovery timeline contradicts the restart prediction | MUST | FIXED. The recovery is now in recorded order: the advice to log out, the 15:10 re-exec, what was still missing, why a log out would not have helped, and the 19:41 restart and 19:47 check. The dashboard sentence is now a conditional about restarts, which is what the record says. |
| Practitioner | P6: the later socket failure has two readings, and its cause is not tied to evidence | MUST | FIXED. The attribution is scoped as in E4, and the cause is tied to the audit rule that caught the process unlinking the socket, not to timing. |
| Practitioner | P7: the recorded stop check can repeat the original mistake | SHOULD | FIXED. Added how the session that kept running was identified, what was checked afterwards, and the limits of the recorded check, with a stricter version. |
| Practitioner | P8: redacted quotations remain | MUST | FIXED. Same change as E8. |
| Practitioner | P9: the mutation score has no defined scope | SHOULD | FIXED in part. The counts are now tied to the first candidate, which failed QA and never landed, and the post says the record does not say how the mutants were chosen. No example mutation is given because the record does not describe one. |
| Practitioner | P10: regression tests do not establish that a whole category is closed | MUST | FIXED. Same change as E15. The property test's claim is stated narrowly (no refusal depends on a wrapper being listed). |
| Practitioner | P11: the release criterion needs a worked boundary, because the open item is also depth one | SHOULD | FIXED. The post says round 18's adversarial pass found the `xargs` case, that by the rule's wording it looks blocking, that the record files it as a case already present on the development tree, and that the record does not explain further. Also listed under open questions. |
| Practitioner | P12: "a text guard can't see it" overgeneralises | SHOULD | FIXED. Now "this guard's literal-root check does not look for it", framed as a design exclusion. |
| Practitioner | P13: exact counts and times have no inspectable basis; add an evidence table | SHOULD | FIXED in part, DECLINED in part. The six runs are now called a precautionary re-run, landing, production move and release finish are separated, and the open item is dated to 15 December. The table is declined: the records are private, and a table would publish internal identifiers. Instead every count and time in the post was re-checked against those records in this pass. |
| Practitioner | P14: the old guard's actual decision on the incident command is unknown | SHOULD | FIXED. The post says which gaps the code reading confirmed and that no hook decision for the incident command is on record. |
| Practitioner | P15: a private scratch default gives no filesystem confinement | SHOULD | FIXED. The setup now says the default only chooses a location and confines nothing, and that the sessions run as the same user as the desktop session, which is why they could write there. |
| Privacy | V1: redaction markers inside quotations | MUST | FIXED. Same change as E8. |
| Privacy | V2: the UID marker breaks commands and differs from the summary's `<uid>` | MUST | FIXED. `<uid>` throughout. The real value is not restored. |
| Privacy | V3: personal framing of the affected user | SHOULD | FIXED. Personal references were made generic ("a user", "the operator"). The shared-account fact is stated as part of the technical setup. |
| Privacy | V4: desktop effects stated as observed when the record only predicted them | SHOULD | FIXED. Now "were expected to fail". A symptom the record does not mention was removed. |
| Privacy | V5: "someone" suggests an unknown person on the machine | SHOULD | FIXED. The actor is now named from the record, as in E3. |
| Privacy | V6: the post does not say who wrote the brief, so blame rests on a QA session and one `&` | SHOULD | FIXED. The post says the orchestrating session wrote the brief and its failure record names it as a contributing cause. The closing contrast now says the brief let all three sessions write under shared roots. |
| Privacy | V7: the second-incident damage wording is wrong | MUST | FIXED. Same change as E4. |
| Privacy | V8: "the dashboard" is not introduced, and a personal reference in the same sentence | NIT | FIXED. Now "Coleoid's control dashboard", and the personal reference is gone. |

FIXED: 43 (two of them only in part, as noted). DECLINED: 1 (the evidence-table part of P13).

### Open questions

- Why round 18's `xargs` depth-one case did not block the landing under the last blocking rule. The record calls it a case already present on the development tree and gives no further reason.
- Whether pytest's two shared-root basetemps came from one call or two, and how the deletion splits between pytest and the cleanup `rm`. The record does not say.
- Which rule in the old guard let the incident command through. No hook decision for it was kept, and the ambiguity-rule route was inferred, not reproduced.
- The second session's literal command was not kept, so the claim that only the unset variable separated it from the first session rests on its own account and a directory listing.

### Edits after the final check

- The final check asked to replace "Three units that were already failing before the incident stayed failed." in the recovery section, because the record calls the units pre-existing only relative to the later 17:15 socket failure and shows only one of them failing before the incident. Re-checked against the infrastructure record. The sentence now reads "Three units were still in a failed state. One of them had also failed on the previous day's boot.", and the E12 row above was corrected to match.
- A second final check asked to correct the verb-list sequence in "The guard, in eighteen rounds", because the abbreviation, `rsync` and `gio` cases were found by QA of the round that unified the verb list, not by the round after it. Re-checked against the incident thread: the adversarial QA pass on that round's tip found them, and the next round was the inversion. The sentence now begins "QA of that round then found `tar --remove`", and the E6 row above was changed to match.
- The second final check asked that this note stop identifying who the affected user was, because that undid the generic wording in the post. The bucket line now says the draft referred personally to the affected user and to the person asked to act during recovery. The V3 row now reads "personal framing of the affected user" and "Personal references were made generic". The E14 and V8 rows no longer quote the removed phrase and name only the kind of detail: a personal reference in the dashboard sentence.
