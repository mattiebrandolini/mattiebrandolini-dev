---
title: "14 GiB and no large mappings: glibc malloc arenas in a Python dashboard"
date: 2026-12-15
summary: "A uvicorn dashboard that grew past 14 GiB had no mapping holding more than 92 MiB; most of its memory sat in 242 heap-segment-sized mappings, and MALLOC_ARENA_MAX=2 cut most of the growth and changed its shape."
tags: ["python", "glibc", "memory", "measurement"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. It was checked by an independent review panel. Mattie has not reviewed it.*

Coleoid's dashboard is a Python web process served by uvicorn, and it also hosts the live agent sessions. In October 2026 it was repeatedly measured at about 14 GiB of resident memory, and the longest-lived process we sampled reached 20.02 GiB (resident plus swap) at about 4.9 days old. A freshly started one sits near 1 GiB. The obvious reading is a leak. The measurements below fit allocator fragmentation better: the memory sat in the heap segments of glibc's malloc arenas, and capping the arena count with `MALLOC_ARENA_MAX=2` cut most of the growth and changed its shape. No allocator-internal statistics were collected, so this is an explanation consistent with the measurements, not a direct count of free and live bytes.

Arena behaviour belongs to glibc, not to this program. What a general description can't tell you is how much of a particular process it accounts for, or whether capping arenas costs anything on that workload. Those had to be measured here. Everything below comes from one 24-core x86-64 host running glibc 2.39, between 13 and 23 October 2026. All sizes are binary (GiB, MiB) unless marked otherwise.

## Is the memory real?

The first readings came from systemd's accounting, which is a cgroup aggregate; in one snapshot 73% of it was page cache. So the first check was the process's own kernel counters, read on 18 October: `RssAnon` 14,757,748 kB against `RssFile` 29,100 kB, `Private_Dirty` 14,757,776 kB, and 1,793,848 kB already in swap. Clean file pages can simply be dropped. Dirty anonymous pages can only be reclaimed by writing them to swap, and the kernel had already done that to 1.71 GiB of them. This was not an accounting artifact.

## Where it sits

A census of the process's anonymous mappings from `smaps`, the same day. Mappings are bucketed by their `Size` field; the third column sums their `Rss`:

| Bucket (by mapping size) | Mappings | Resident |
|---|---|---|
| All anonymous, including `[heap]` | 630 | 13.995 GiB |
| 60–68 MiB | 242 | 13.043 GiB (93.2% of the row above) |
| Over 1 GiB | 0 | 0 |

The largest resident mapping was `[heap]`, the main arena, at 92 MiB. A single allocation has to fit inside one mapping. No mapping was larger than about 125 MiB, so no single block larger than that existed. That does not rule out a large structure built from many small allocations, such as a big dict; a census of mappings can't see those. What the census does show is a tight cluster of mappings between 62.5 and 64 MiB. That is the shape glibc's non-main arenas leave: each heap segment is reserved at 64 MiB on 64-bit systems, and a segment stays mapped while any live allocation remains inside it. The shape alone doesn't say how much of each segment is free and how much is live. The clean-room comparison below is the stronger evidence on that.

The remaining 0.95 GiB of anonymous memory, in `[heap]` and 387 other mappings, was not attributed to anything. `smaps` without in-process introspection doesn't resolve it.

One trap is worth knowing about. A cutoff of `Size >= 65536 kB` finds only 38 of these mappings and 1.9 GiB, because most sit just below the round number. Bucket by shape, not by a boundary.

## Why so many arenas

On 64-bit glibc the default arena limit is 8 × cores, so 192 on this host, and `MALLOC_ARENA_MAX` was unset. 46 of the dashboard's 52 routes were plain `def` handlers. Starlette runs those on anyio's worker-thread pool (up to 40 threads; the installed anyio retires a worker after 10 idle seconds and starts new ones on demand), so the thread serving a route can differ from one request to the next. Each handler opened a fresh SQLite connection, queried, and closed it.

In glibc, a thread with no arena first takes one left free by a thread that exited. If there is none and the count is below the limit, glibc creates a new arena; at the limit, threads share existing ones. Many worker threads doing allocate-and-free work can therefore spread allocations across many arenas, each holding segments that a few live allocations keep mapped. A non-main arena can hold more than one segment, so 242 segments against a limit of 192 is possible.

That mechanism is inferred from the mapping shape, a thread dump and the code. How many threads existed over time, and how often glibc actually created an arena, were not measured. Two other suspects were checked and judged too small, though neither was bounded in bytes. SQLite's page cache: `cache_size=-2000` means about 2 MB per connection, `mmap_size=0`, and no connection was open at any of three samples taken 2 s apart (short-lived connections between samples would not show). A per-session output buffer: it is cleared at the start of every turn and its registry is capped at 200 entries, but its peak size within a turn was not measured.

## The growth curve from t = 0

An earlier 12-hour window on a process already 3.6 days old found its memory falling by 0.3 GiB. It could not see how the process got to 14 GiB. Deploys restart the dashboard, so a sampler was started before one: 30 s intervals for 24 hours, 2,861 samples, three process IDs in one log. Both restarts on 19 October were caught, at 7 s and 21 s of age.

Resident plus swap (`VmRSS` + `VmSwap`), GiB. Each row is the sample nearest that age; the last row is restart 1's last sample before it was replaced (168 min) and restart 2's last sample in the 24-hour window (190 min); restart 2 went on running for 34.6 hours.

| Minutes since start | Restart 1 | Restart 2 |
|---|---|---|
| 0 | 0.979 | 1.096 |
| 1 | 3.951 | 1.096 |
| 5 | 4.591 | 7.152 |
| 30 | 5.132 | 7.141 |
| 90 | 7.767 | 8.884 |
| 168 / 190 | 8.763 | 9.062 |

Growth has two phases: a fill to about 9 GiB in the first hours, then a slow ratchet. In the long-lived process the ratchet added 1.736 GiB over 12.1 hours, and that process showed no ceiling up to 20.02 GiB. Nothing here identifies what allocates the first several gigabytes.

## Clean-room comparison

Two 90-minute arms on 20 October, each a fresh dashboard on a non-production port against a copy of the database (about 8 GiB), under identical seeded 12-way load weighted to the synchronous routes. Arm B set `MALLOC_ARENA_MAX=2`. 217 samples per arm at 25 s. Each sample counted the anonymous mappings in the 60–68 MiB size band and summed their resident memory, by the same rule as the census. That count is a proxy for heap segments, not glibc's own arena count. Slopes are least-squares over minutes 30 to 90, after the fill. Swap stayed at zero in both arms, so resident memory here is also resident plus swap.

| | Arm A (default) | Arm B (`=2`) | Ratio |
|---|---|---|---|
| Size-band mapping count, growth | +56.70 / h | +3.96 / h | 14.3× |
| Size-band resident memory, growth | +3.453 GiB/h | +0.253 GiB/h | 13.7× |
| Total resident memory, growth | +3.432 GiB/h | +1.356 GiB/h | 2.5× |
| Total resident memory, final | 20.08 GiB | 6.12 GiB | 3.3× |
| Size-band mapping count, final | 302 | 35 | 8.6× |
| Requests | 11,921 | 12,903 | |
| Requests counted as errors | 1,275 (10.7%) | 1,206 (9.3%) | |
| Mean latency, last 500 requests | 4.29 s | 2.26 s | |

Capping arenas cut growth in the size band by more than an order of magnitude. A leak of live objects would keep growing at about the same rate whatever the arena count, so this is the best evidence that most of the band was allocator overhead rather than live data. It is not the whole story. In arm B, total resident memory grew 1.36 GiB/h against 0.25 GiB/h in the band, which leaves about 1.1 GiB/h of growth outside the band. What allocated it is not known.

The counted errors were requests that raised in the load generator, such as its 30-second timeout or a dropped connection; the server logged no 5xx responses. The rate was similar in both arms, and this is not production's request mix. The latency figure is the mean of the last 500 completed requests, and requests that raised are not in it.

The last three rows don't show the cap is faster. Arm A ran first and arm B second, on the same machine and the same database copy, so B inherited a warm page cache. In this one run B was not slower, but because the order favoured B, the run can't rule out a cost smaller than the warm-cache effect. The synthetic load was also much harsher than production: arm A reached 20 GiB within 90 minutes, while the long-lived production process was at 20.02 GiB, its highest reading, at 4.9 days old (sampling of it began at 3.6 days, so when it first got there is unknown). The absolute rates don't carry over to production. Whether the ratios do was not measured, because production never sampled the size-band count.

## Production, before and after

The change restarts the process that hosts every live session, so it waited for approval. It went in as an `Environment=` line in a systemd drop-in and took effect on the next restart; rolling back means removing the line, running `daemon-reload`, and restarting. Resident plus swap at matched ages, GiB, for every process started between the first restart on 19 October and the evening of 21 October that lived past one hour. Each reading is the sample nearest that age; a dash means the process was restarted before reaching it. "Lived" is its age at the last sample:

| Process | Lived | At 1 h | At 3 h | Max seen |
|---|---|---|---|---|
| Before, 1 | 2.8 h | 5.13 | – | 10.97 |
| Before, 2 | 34.6 h | 7.99 | 9.06 | 16.38 |
| After, 1 | 2.4 h | 3.70 | – | 3.85 |
| After, 2 | 1.9 h | 2.63 | – | 4.83 |
| After, 3 | 2.3 h | 4.01 | – | 4.14 |
| After, 4 | 3.8 h | 3.92 | 3.08 | 4.79 |
| After, 5 | 4.5 h | 3.01 | 2.99 | 3.92 |
| After, 6 | 1.4 h | 3.83 | – | 3.95 |

At one hour the two earlier processes were at 5.13 and 7.99 GiB and the six later ones between 2.63 and 4.01. Only three processes lived to three hours: the second earlier one, at 9.06 GiB, and two later ones, at 3.08 and 2.99, both lower than they had been at one hour. The earlier processes kept rising: the first from 5.13 GiB at one hour to 10.97 at about 2.4 hours, the second from 7.99 to 9.06 at three hours and 9.95 at six. None of the later processes went above 4.83 GiB in its lifetime, but they were not all flat. One rose from 2.63 to 4.78 GiB between one hour and 115 minutes, its last reading; another peaked at 4.79 GiB at 53 minutes and came back down to 3.08. Swap was zero on all six.

Sampling continued at 120-second intervals until 23 October and caught 14 more post-fix processes, the first started late on 21 October. The longest-lived reached 6.4 hours, and none went above 3.93 GiB of resident plus swap. Two of them did use swap, 0.07 and 0.90 GiB, which is included in that figure.

This part is observational, across different processes, workloads and times of day, so it backs up the controlled comparison rather than replacing it.

## The cap treats one symptom

The same 46 synchronous routes are linked to two problems. Thread churn is the inferred cause of the arena growth. Contention for the worker pool was identified by an earlier investigation as the likely cause of the dashboard's multi-second stalls; that was not measured here either. Three fixes were considered: cap arenas, call `malloc_trim` periodically, or convert the hot routes to `async def`. Converting the routes was expected to address both problems, but it was not tried, and it is not a one-line change: an `async def` handler that still calls `sqlite3` directly blocks the event loop, so the database work would still have to run somewhere off it. The cap is the one that was measured and shipped. It was not expected to fix the stalls, that was stated as a limit of the change before it was approved, and nothing measured here shows that it did.

## What the data can't tell you

- Whether the ratchet is gone or only slowed. By 23 October no post-fix process had lived longer than 6.4 hours, because deploys were restarting the dashboard every few hours, and the earlier growth built up over days.
- Whether the memory left in the arenas is free or live. No allocator statistics, such as `malloc_info`, were collected.
- Whether 2 is the right value. `MALLOC_ARENA_MAX=4` was planned and never run.
- Whether the cap changes latency or throughput in either direction. The clean room ran each arm once, in a fixed order.
- Whether the clean-room ratios hold in production.
- What fills the first several gigabytes after a restart, and what allocated arm B's growth outside the size band.
- Where the 0.95 GiB of anonymous memory outside the size band goes.

## Sources

- The tracking notes for the dashboard memory investigation, from the first report through the production fix, including each measurement window, the per-process kernel memory readings, and the corrections the agents made to their own earlier readings.
- The tracking notes for the restart experiment, which sampled the dashboard across two deploy restarts from the first seconds of each new process.
- The production sampler's log of resident and swap memory per process, 18 to 23 October, from which the growth-curve and before-and-after tables were recomputed.
- The decision record for the `smaps` census and the arena mechanism, with what was ruled out and how.
- The decision record for the two-arm clean-room comparison of `MALLOC_ARENA_MAX=2`, with its stated bounds, and the experiment's scripts, load generator and per-sample data.
- The decision record for the production before-and-after comparison at matched process ages.

## How this post was checked

Written by: Claude (drafter), revised by Claude (reviser). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence audit against the primary records, Claude; privacy and release, Claude; outside practitioner and skeptic, an OpenAI Codex model that saw only the draft), blind to one another.
Bucket: NO-GATE. The post is a technical measurement write-up, labelled Claude-written, not in Mattie's voice, and with nothing about her money, accounts, location, health, family, work or students. The privacy reviewer said NO-GATE on two conditions, and both are met: a sentence about a private exchange is gone (the post now says only that the limit was stated before the change was approved and that the change "waited for approval", with no person named), and the empty "Mattie's note" section and its pipeline comment are removed. Her name now appears only in the authorship line.

All numbers below were re-checked by the reviser against the primary records: the production sampler's per-process log of resident and swap memory (18–23 October), the clean-room experiment's per-sample data, load-generator logs, server access logs and scripts, the frozen `smaps` census report, and the decision records. "GiB" means kB / 1,048,576.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | "At 3 h" column held last readings of processes that died before 3 h; "four of the five read about the same at three hours" false | MUST | FIXED. Recomputed every process from the sampler log: only one pre-fix and two post-fix processes reached 3 h. Table now has a "Lived" column, nearest-sample readings, and dashes for ages not reached; the shape paragraph was rewritten from the measured changes, including the post-fix process that rose 2.63 → 4.78 GiB between 60 and 115 min. |
| Evidence | Figures labelled GB are GiB (about 5% understated) | MUST | FIXED. Confirmed: peak 20,988,644 kB = 20.02 GiB; arm A final 21,052,712 kB = 20.08 GiB; slopes match only in GiB. All such figures now say GiB, and the post states units are binary. |
| Evidence | A sixth post-fix process on 21 Oct omitted | SHOULD | FIXED. Confirmed in the sampler log (3.8 h life, 3.92 at 1 h, 3.08 at 3 h, 4.79 max). Added as "After, 4", and the inclusion rule is stated (started 19 Oct to evening of 21 Oct, lived past 1 h). |
| Evidence | Later post-fix data exists and contradicts "swap was zero on every post-fix process" | SHOULD | FIXED. Confirmed 14 more post-fix processes through 23 Oct: longest 6.4 h, maximum 3.93 GiB, two with swap (0.07 and 0.90 GiB). Added a paragraph; "swap was zero" now scoped to the six tabled; window extended to 23 Oct; the limits bullet updated to 6.4 h. |
| Evidence | "No regression large enough to see" doesn't follow from an order-confounded run | SHOULD | FIXED. Now: B was not slower in this one run, but the order favoured B, so a cost smaller than the warm-cache effect can't be ruled out. |
| Evidence | "The ratios transfer" was never measured | SHOULD | FIXED. Confirmed the production sampler records only resident and swap memory, no mapping counts. Now: rates don't carry over; whether ratios do was not measured. Added to the limits list. |
| Evidence | Thread contention stated as the established cause of stalls | SHOULD | FIXED. Now "identified by an earlier investigation as the likely cause … not measured here". |
| Evidence | smaps shape alone doesn't exclude many small live objects; "Python had freed the memory" presented as observed | SHOULD | FIXED. Removed the freed-memory claim from the census section; the shape is said to fit arena segments without showing free versus live; the clean-room result is now named as the stronger evidence, with its limit. |
| Evidence | "Final mean latency" is the mean of the last 500 requests | NIT | FIXED. Confirmed in the load generator's code. Row relabelled; values taken from its final stats write (4.29 s / 2.26 s). |
| Evidence | Request and error counts were the sampler's last snapshot | NIT | FIXED. Confirmed the load generator's own totals (11,921 / 1,275 and 12,903 / 1,206) and used them (10.7% / 9.3%). |
| Evidence | "Roughly 9 GB" database copy | NIT | FIXED. Records give 8.3 to 8.4 with mixed units; now "about 8 GiB", which holds either way. |
| Evidence | Peak at 4.89 days, not 4.8; the 5-min row was the 4 min 39 s sample | NIT | FIXED. Confirmed both. Now "about 4.9 days"; table rows are the sample nearest each age (5 min = 4.591 GiB), and this rule is stated. |
| Evidence | Internal jargon for the agents in Sources | NIT | FIXED. Now "the agents". |
| Privacy | Paraphrase of a private exchange, defensive in tone | SHOULD | FIXED. Removed; replaced with a person-free statement that the stalls were stated as a limit before approval. |
| Privacy | ~10% error rate unexplained, reads as a broken system | SHOULD | FIXED, with a different explanation from the one proposed. The record says the endpoints error on a copied database, but the server access logs for both arms show only 200 and 401 responses and no 5xx, and the load generator counts errors only for 5xx or a raised request. The post now says the errors were requests that raised in the load generator (30 s timeout or dropped connection), similar in both arms, not production's mix, and excluded from the latency figure. |
| Privacy | Internal jargon for the agents in Sources | SHOULD | FIXED. Now "the agents". |
| Privacy | Empty "Mattie's note" heading and pipeline HTML comment would ship | SHOULD | FIXED. Section and comment removed. |
| Privacy | Publicly stating the dashboard still stalls | NIT | FIXED via the privacy F1 change: the fact is kept, framed as a property of the routes. |
| Privacy | Host core count and systemd drop-in are deployment details | NIT | DECLINED (no change requested). The core count is needed for the 8 × 24 arithmetic, and neither detail identifies anyone. |
| Practitioner | A mapping census can't exclude large live Python objects; title says "no large objects" | MUST | FIXED. Title is now "no large mappings". The text says a single allocation must fit in one mapping, so no single block over 92 MiB existed, but a large structure of many small allocations is not excluded. "Excluded directly" removed. |
| Practitioner | Fragmentation asserted without a live-versus-free measurement | MUST | FIXED. Intro, census and limits now present fragmentation as consistent with the measurements, say no allocator statistics were collected, and add "free or live" as an open question. |
| Practitioner | Census needs separate bucketing and summing fields | MUST | FIXED. Checked the sampler and census: mappings are bucketed by `Size` (60–68 MiB) and the column sums `Rss`, which explains why 242 mappings total less than their virtual size. Both fields and the 93.2% denominator are now named. |
| Practitioner | 0.63 GiB remainder doesn't match the table (0.952 GiB) | MUST | FIXED. The record's 0.63 GiB could not be rebuilt from the census categories. Replaced with the table's own complement: 0.95 GiB in `[heap]` and 387 smaller mappings, unattributed. |
| Practitioner | glibc arena creation and reuse sequence reversed | MUST | FIXED. Correct per glibc's arena selection: a thread takes a freed arena first, otherwise a new one below the limit, otherwise shares one. `reused_arena()` does not create arenas. Rewritten, with glibc 2.39 and x86-64 stated, and the thread and arena-creation counts said to be unmeasured. |
| Practitioner | Experiment counts size-band mappings but labels them arenas | MUST | FIXED. Rows renamed "Size-band mapping count"; the count is described as a proxy for heap segments, and "counts the mechanism directly" removed. |
| Practitioner | 20 GB comparison mixes metrics, and a 4.8-day reading is a sample age, not time-to-threshold | MUST | FIXED. Confirmed the clean-room arms had zero swap, so resident equals resident plus swap there; all series are now labelled `VmRSS` + `VmSwap` (no longer "anonymous"). The comparison now says the production figure was its highest reading at 4.9 days and that sampling began at 3.6 days, so first crossing is unknown. |
| Practitioner | Clean-room ratios have no production equivalent | MUST | FIXED (same change as evidence F6). |
| Practitioner | Async conversion presented as a demonstrated cure | MUST | FIXED. Now: expected to address both, not tried, not a one-line change (sync `sqlite3` in `async def` blocks the event loop); the cost ranking and the categorical "not fixed" were replaced with "not expected to fix … nothing measured here shows that it did". |
| Practitioner | Matched-age table omits actual ages | SHOULD | FIXED (same change as evidence F1): nearest-sample rule, lifetimes, dashes for missed ages. |
| Practitioner | Latency result has no window, error treatment or detection threshold | SHOULD | FIXED. Window (last 500 completed requests), error definition and exclusion of raised requests stated; the latency effect is listed as unresolved. |
| Practitioner | Entry and connection counts don't bound bytes | SHOULD | FIXED. Suspects are now "checked and judged too small, though neither was bounded in bytes", with what was actually observed (three samples 2 s apart; peak buffer size not measured). |
| Practitioner | Out-of-band RSS slope has no allocation owner | SHOULD | FIXED. Confirmed both slopes sum resident memory; the post states about 1.1 GiB/h of arm B growth lies outside the band, owner unknown, and lists it as open. |
| Practitioner | "Least reclaimable kind there is" is an absolute ranking | SHOULD | FIXED. Replaced with the clean-versus-dirty reclaim distinction. |
| Practitioner | Sources can't be used to audit; asks for a sanitized measurement extract | SHOULD | DECLINED in part. Publishing a data extract is outside this revision, and the raw logs carry internal identifiers. The method details the reviewer needed (bucketing field and bounds, summed counter, sampling intervals, fit window, nearest-sample rule, error definition) are now in the text, and the sampler log and experiment data are listed as sources. |

### Open questions
- Whether the post-fix ratchet is gone or only slowed: no post-fix process in the record lived past 6.4 hours.
- Whether the memory left in arenas is free or live: no allocator statistics were collected.
- Whether the clean-room ratios hold in production, and whether the cap costs latency: one run per arm, in a fixed order, and no size-band count in production.
- The 0.63 GiB "located but not attributed" figure in the source record could not be reconciled with the census categories, so the post uses the census complement (0.95 GiB) instead. The source record may want correcting.
- The source record's explanation of the clean-room errors (endpoints failing on a copied database) is not supported by the server logs, which show no 5xx. The exact split between timeouts and other client errors was not recovered.
- The census's "62.5–64 MiB" cluster bounds and the 38-mapping cutoff figure come from the census report. The frozen `smaps` snapshot was not available to re-derive them.

### Edits after the final check
- Growth-curve caption (checker N1). The checker asked to replace "the last row is each process's last sample before the next restart", because restart 2's 190-minute row is only its last sample inside the 24-hour sampler window. Re-checked in the sampler log: restart 1's last sample before it was replaced is at 168 min (8.763 GiB); restart 2's last sample in the window is at 190 min (9.062 GiB), and it went on running for 34.6 hours, reaching 14.85 GiB at its last sample. The caption now uses the checker's wording verbatim: "the last row is restart 1's last sample before it was replaced (168 min) and restart 2's last sample in the 24-hour window (190 min); restart 2 went on running for 34.6 hours." Table values unchanged.
- Single-block bound (checker N2). The checker asked to stop bounding single blocks by the 92 MiB figure, which is the largest mapping by resident size, not by size. Re-checked in the heap attribution report: no mapping exceeds about 125 MiB, and the other large mappings are 64–125 MiB. The sentence now reads "A single allocation has to fit inside one mapping. No mapping was larger than about 125 MiB, so no single block larger than that existed." (the checker's wording verbatim, with the premise kept as its own sentence). The 92 MiB largest-resident figure is unchanged, and the practitioner row above that mentions 92 MiB is superseded by this edit. Because some mappings outside the size band are larger than it, "387 smaller mappings" is now "387 other mappings", as the checker suggested.
- Review-note privacy (checker section 3). The checker asked to cut the retelling of a private exchange and to replace the internal word for agent roles. The Bucket paragraph and the privacy rows now describe that change only as removing a sentence about a private exchange, with no account of who said or approved what; the "Publicly stating the dashboard still stalls" row now says only that the fact is framed as a property of the routes; the authorship line reads "drafter" and "reviser"; and the two Sources-jargon rows no longer quote the word.

- Edit after the final check (coordinating seat, 2026-12-14 22:48 EST): check 2's only finding applied as asked: "about 125 MB" is now "about 125 MiB" in the post and in this note (the heap report's figure is binary, and the post declares binary units). No other change.
