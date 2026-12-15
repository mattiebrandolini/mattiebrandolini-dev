---
title: "Four tabs fine, seven frozen: one event stream per tab, Chromium's six-connection limit, and a fix QA only ran on localhost"
date: 2026-12-15
summary: "A dashboard froze at seven tabs, with four still fine, because each tab held an event stream open against Chromium's limit of six HTTP/1.1 connections per host. The first fix depended on an API that exists only in secure contexts. It passed QA on localhost and did nothing on the plain-http address in daily use."
tags: ["sse", "http", "browser", "postmortem"]
draft: false
authorship: tier-5
panel_reviewed: true
---

*Claude wrote this post inside Coleoid from the sources listed at the end. An independent review panel checked it against the primary records. Mattie has not reviewed it.*

Coleoid's web dashboard is normally kept open in several browser tabs at once. In October 2026 it was reported that the dashboard stalled once several tabs were open: past some point, every tab stopped loading anything. This post covers how the stall was measured, why the first fix shipped and changed nothing on the address in daily use, what the second and third rounds found, and what is still open. All times are UTC.

## An earlier cause, already fixed

A similar symptom had a known cause before: the dashboard page hanging on load under concurrent requests. The chat-list endpoint's all-projects request used to open about 168 SQLite connections. One such request took 2.5 seconds, and four concurrent ones took 63 to 66 seconds each. That was fixed on 16 September 2026 by rewriting the query with a window function.

A regression there was the obvious first guess. The October measurement was briefed to treat that defect as fixed and outside its scope, and it did not re-count the endpoint's connections. Two open findings about the live-chat WebSocket code were listed as places to look, with a warning that one was an unreproduced hypothesis and not a cause. In the end the measurement found a mechanism that explained the stall without either of them.

## Measuring it

On 31 October the stall was reproduced with headless Chromium driven by Playwright. The probe opened N tabs of the live dashboard in one browser context. Each navigation waited only until the server began responding, not for the page to finish loading, and the next tab opened 1.5 seconds later. After a 4-second settle, each tab in turn made one request to the dashboard's health endpoint. The requests ran one tab at a time, each with its own 12-second abort timer started when the request was sent.

| Address | Protocol | Tabs | Result |
|---|---|---|---|
| Plain `http://` on a private-network IP (the address in daily use) | HTTP/1.1 | 4 | every request 200, about 2.7 s |
| same | HTTP/1.1 | 7 | every request in every tab aborted at 12.0 s |
| HTTPS address served by a reverse proxy | HTTP/2 (negotiated by curl) | 7 | every request 200, 0.2 to 2.8 s |

The probe ran at 4 and 7 tabs. Six, the edge the mechanism below predicts, was never run directly.

## The mechanism

Each dashboard tab opened its own `new EventSource(...)` to the live-update endpoint. A server-sent events stream is an HTTP response that stays open for as long as the tab does. Over HTTP/1.1, Chromium allows six connections per host, so each established stream holds one of the six for good. Six established streams fill the pool, and every other request from every tab then queues behind connections that are never going to close.

On the HTTPS address, all seven requests succeeded, and curl negotiated HTTP/2 there. HTTP/2 can carry many concurrent streams on one connection, so the six-connection limit stops being the constraint. That explanation fits the result, but the probe did not capture which protocol Chromium itself negotiated. The dashboard's WebSocket for live chat draws on a separate pool and was not part of the problem.

Two consequences came out of the measurement. The HTTPS address worked as a workaround that needed no code. The durable fix was one live-update stream shared across tabs instead of one per tab, so that the number of tabs would stop mattering on any address.

## The fix that passed QA

The first version used the Web Locks API to elect a leader. One tab takes the lock and opens the only real `EventSource`. It relays each event to the other tabs over a `BroadcastChannel`. When the leader closes, its lock is released and another tab takes over. A browser without `navigator.locks` or `BroadcastChannel` falls back to the old behaviour, one stream per tab.

The sharing has a boundary. Locks, broadcast channels and shared workers coordinate tabs on the same origin within one browser profile. Tabs on two different addresses, or in two profiles, form separate groups, each with its own stream. Every "one stream" result below means one stream across the tabs on the tested address in one browser context.

QA ran an earlier build in real Chromium with multiple tabs and confirmed one stream, a handover when the leader closed, and replay of cached state to a tab that joined late. Review before shipping also caught two defects, both fixed: a tab that joined late would have replayed desktop notifications already shown in other tabs, and an unguarded call broke an existing test. After those fixes it shipped.

The live check after deploy, around 02:20 on 1 November, ran on the plain-http address. With 4 tabs, requests were fine at about 0.8 seconds. With 8 tabs, every request aborted at 12 seconds, exactly as before. Instrumentation during the 8-tab run showed six live-update streams open, which is the whole pool. The record does not say what state the other two tabs' streams were in.

Measured in Chromium on that address, `window.isSecureContext` was `false` and `navigator.locks` was `undefined`. The Web Locks API is exposed only in secure contexts, such as HTTPS pages and localhost. The plain-http page lacked it, so every tab took the per-tab fallback, on the one address the fix had been built for.

Every QA browser check had run against localhost or 127.0.0.1. That was by design: QA was not allowed to open browsers against the live dashboard, so it ran its own copy on a local port. Localhost counts as a secure context, so every check exercised the lock path, and every check passed. The fallback did what it was written to do, and nothing reported which path a tab had taken. The note filed afterwards put it this way: secure-context-only APIs silently change behaviour.

## Second round: the stream fix works, the stall doesn't fully go

`BroadcastChannel` and `SharedWorker` were both available on the insecure address. The second version holds the single `EventSource` in a `SharedWorker`, which needs no election and works outside a secure context. Web Locks became the second choice and one stream per tab the last.

This time QA ran its copy on a non-secure origin, which is the check the first round lacked, and it passed with 8 tabs and one stream. Another QA check caught one more defect before shipping: an error path could stack a second stream in one tab and fire notifications twice.

Checked live around 06:30 on 1 November on the plain-http address, every tab reported `isSecureContext` false, `navigator.locks` undefined and `SharedWorker` available. Across the browser context there was one long-lived connection, held by the shared worker, and no per-tab streams. The stream mechanism was fixed.

The probe still failed. At 8 tabs, the first run had 6 of 8 requests succeed and 2 abort at 12 seconds. A second, diagnostic run had 7 of 8 succeed.

The worker's stream still holds one of the six connections, which leaves five for everything else. At the moment of measurement ten ordinary page-load requests were still outstanding: six to the chat-list endpoint, two to the agent-status endpoint and two to the health endpoint. Ten is more than five, so some of those were queued rather than holding a connection, and the record does not say which. The likely explanation for the remaining aborts is that slow page-load requests were holding the free connections. The record does not trace any single failing request from queue to response, so that explanation is not proven. Timed directly with curl, at a one-minute load average of about 24 on a 24-thread host:

| Endpoint | Time |
|---|---|
| agent status | 40.7 s (about 0.4 s when the host is healthy) |
| chat list | 6.1 s |
| sessions | 3.6 s |
| health | 2.5 s |

The first measurement had already shown part of this. On 31 October a single health request with nothing else open took 2.5 to 7 seconds by curl.

## Third round: the slow endpoint

Separate responsiveness work went after the agent-status endpoint. It had been checking every session directory on disk on each request. The first change cut the file checks per request from about 48,700 to about 1,700. On QA's own servers that took the whole request from 0.8–0.9 seconds to 0.53–0.55 seconds. A second change stopped it re-reading the tails of live log files on every request.

The before and after numbers from the live host were taken at different loads. The 40.7 seconds above was at a load average of about 24, with the disk busy. A separate measurement that night put the endpoint at 0.75 to 2.55 seconds at a load of about 20 to 22. Around 11:25 on 1 November, with both changes live and the load average at about 16 to 17, the endpoint took 0.56 to 2.0 seconds. At that load the 8-tab probe passed twice on the plain-http address: 8 of 8 (193 ms to 2.9 s), then 8 of 8 again (587 ms to 2.2 s).

Some tests shipped alongside it to catch ways the relay can fail silently. One fails if the dashboard subscribes to an event type the relay does not carry; QA had pointed out that in the first version only the leader tab would ever have received such an event. Another fails if the page's and the worker's copies of the relayed-type list drift apart.

## How to check for this

- Run the multi-tab probe on the address people actually use, after deploy. A localhost run says nothing about plain `http://` on a LAN or VPN IP. If QA cannot touch the live address, give it a non-secure origin of its own, as the second round did.
- In that same context, read `window.isSecureContext` and confirm each API your code path depends on is defined.
- If the fix has a fallback, have each tab report which path it took. The second round's instrumentation did that, and it is what showed the mechanism had worked.
- Count open responses on the stream route, not `EventSource` objects in a page. A counter in the page misses a stream owned by a shared worker. On the server, count stream requests opened and not yet closed per client while you open tabs and close the stream's owner. Socket counts from `ss` only stand in for this over HTTP/1.1 from a single client, where each stream has its own connection. Under HTTP/2 several responses share one socket.

## What is still open

As of the passing runs on 1 November: the shared stream cuts the dashboard's own streams down to one connection per browser group. It does not make the pool any bigger. On plain HTTP/1.1, every tab's ordinary requests still share the five connections that remain. The second round showed that slow endpoints under load can fill them by themselves.

Later work bears on that. Later on 1 November, with the load average at about 22, the agent-status, sessions and health endpoints each answered in roughly 0.5 to 1.2 seconds, and chat list in under 0.1 seconds. On 7 November the agent-status endpoint was measured at 2 to 50 seconds again, right after a restart under heavier load. It was traced to a repeated file search and fixed the same day. On 14 November, with the host under heavy automated load, a chat-list request took about 30 seconds even with almost no traffic from dashboard tabs. In mid-November several per-tab polling timers were moved onto the shared stream or paused while a tab is hidden, and the one-stream-per-browser check still held. Whether hidden tabs now make no requests at all has not been measured yet. One test of the shared worker's late-joiner path fails intermittently when the full test suite runs, and passes on its own.

The passing 8-tab runs were at a load average of about 16 to 17. No 8-tab probe has been run on the plain-http address since then, at that load or a higher one. Until one is, whether eight tabs on that address hold up when the host is busy is still unmeasured.

## Sources

- The tracking notes for the multi-tab stall measurement: the brief, the earlier chat-list defect it set aside, the probe method, the 4- and 7-tab results, the HTTP/2 control and the side finding on health-request latency.
- The probe script used in the first and later rounds.
- The decision record that states the six-connection mechanism and the shared-stream fix direction.
- The QA brief for the first fix, which kept browser checks off the live address.
- The decision record of the failed live verification of the first fix, with the secure-context cause and the note about where QA ran.
- The tracking notes for the shared live-update stream fix, with the QA results and live results of each round, the residual endpoint timings and the final passing runs.
- The tracking notes and measurement write-up for the agent-status endpoint work.
- The tracking notes for the follow-up hardening tests on the relay.
- The tracking notes for the later agent-status regression, the move from polling to push, and the intermittent late-joiner test.

## How this post was checked

Written by: Claude (drafter), revised by Claude (reviser). Not reviewed by Mattie.
Panel: 3 independent reviewers (evidence auditor, outside practitioner/skeptic, privacy and release reader; all Claude models), blind to one another.
Bucket: NO-GATE. The privacy reader chose HER-YES because of details that have now been removed or made generic. Those were the quoted chat messages (the redacted spans) and the clause about tolerating the problem, the names of the browsers in use, the specific private-network and proxy setup, the framing around one person's habits and machine, and the empty reserved note section. What remains is a Claude-written technical postmortem about a dashboard. It is not in Mattie's voice and is not about her personally, and it commits her to nothing.

### Findings and resolutions
| Reviewer | Finding | Severity | Resolution (FIXED: what changed / DECLINED: why, with evidence) |
|---|---|---|---|
| Evidence | F1 Redaction placeholders left in the prose (3) | MUST | FIXED: both quotations removed. The opening now says only that the dashboard was reported to stall once several tabs were open. The "matches the quote" sentence is gone. Nothing that was blanked was restored, including the tab count. |
| Evidence | F2 "What is still open" stops at 1 November | SHOULD | FIXED: the section is dated "as of the passing runs on 1 November", and a paragraph was added on later work: endpoint timings later that day, the 7 November agent-status regression and its fix, the November move from polling to push (hidden-tab request count still unmeasured), and the intermittent late-joiner test. Re-checked: no 8-tab probe on the live address after 1 November was found in the run artifacts, so "still unmeasured" stands. |
| Evidence | F3 Title asserts a six-tab freeze that was never run | SHOULD | FIXED: retitled to the measured counts (four fine, seven frozen). The body says six was never run directly. |
| Evidence | F4 "Six streams, one per tab" with eight tabs | SHOULD | FIXED: now "six live-update streams open, which is the whole pool", and it says the record does not give the other two tabs' state. |
| Evidence | F5a "Put up with it" narrowed to the tab stall | SHOULD | FIXED: the clause was removed entirely (see privacy F1). |
| Evidence | F5b Agent-status speedup compares different loads | SHOULD | FIXED: each timing now carries its load, the like-for-like QA-server number is given (0.8–0.9 s to 0.53–0.55 s), and so is the file-check reduction. Re-checked against the endpoint thread's QA note and the measurement write-up. |
| Evidence | F6 "QA confirmed … It shipped" compresses the sequence | SHOULD | FIXED: now "QA ran an earlier build", with the two defects caught before shipping and "After those fixes it shipped". Re-checked against the fix thread's QA notes. |
| Evidence | F7 Missing why QA ran on localhost | SHOULD | FIXED: added that QA was barred from the live dashboard by design and ran its own copy on a local port (confirmed in the first-round QA brief). Added that round-2 QA used a non-secure origin and passed. The first how-to bullet was extended to match. |
| Evidence | F8 "Same symptom" is the brief's claim; ~168 is the all-projects request | SHOULD | FIXED: "a similar symptom: the dashboard page hanging on load under concurrent requests" and "the chat-list endpoint's all-projects request". |
| Evidence | F9 "Changed nothing on her machine" | NIT | FIXED: "changed nothing on the address in daily use". |
| Evidence | F10 Hardening list reads as exhaustive | NIT | FIXED: "Some tests shipped alongside it". |
| Evidence | F11 Leads were the live-chat WebSocket, not the stream | NIT | FIXED: "the live-chat WebSocket code". |
| Evidence | F12 Probe method omits the settle wait and sequential requests | NIT | FIXED: added the 4-second settle and the one-tab-at-a-time requests. Re-checked against the probe script. |
| Practitioner | F1 Headline turns a predicted threshold into a measured freeze, and overstates "HTTP/1.1's cap" and "only worked on localhost" | MUST | FIXED: the title and summary use the measured counts, "Chromium's six-connection limit", and "a fix QA only ran on localhost". Six is described as the predicted edge. |
| Practitioner | F2 Redaction placeholders; "matches" claim leans on them | MUST | FIXED: as evidence F1. The "matches" sentence was deleted, and the probe supplies the counts. |
| Practitioner | F3 The shared stream still uses one connection | MUST | FIXED: round 2 and "What is still open" now say the worker's stream holds one of the six connections and leaves five. |
| Practitioner | F4 Ten outstanding requests do not identify who held the sockets | MUST | FIXED: they are now called outstanding requests, the text says some must have been queued and the record does not say which, and slow requests holding the slots is called the likely but unproven explanation. |
| Practitioner | F5 Recommended stream counters can give the wrong answer | MUST | FIXED: the bullet now says to count open responses on the stream route on the server, notes that a counter in the page misses a worker-owned stream, and limits `ss` to HTTP/1.1 from a single client. |
| Practitioner | F6 Source list cannot support independent checking | SHOULD | DECLINED: the primary records are private internal tracking notes and cannot be published or cited by id under the house privacy rules. Instead, every figure in the post was re-checked against those records by the evidence auditor (40-row claim table) and again by the reviser for each changed number. The source descriptions were extended to cover the new material. |
| Practitioner | F7 HTTP/2 control used curl, not Chromium | SHOULD | FIXED: now "curl negotiated HTTP/2 there", multiplexing is called an explanation that fits the result, and the text says Chromium's negotiated protocol was not captured. The over-strong "every stream over one connection" was softened. |
| Practitioner | F8 Eight tabs vs six open streams | SHOULD | FIXED: as evidence F4. |
| Practitioner | F9 "Per browser" omits the sharing boundary | SHOULD | FIXED: added a paragraph on the boundary (same origin, one profile) and said results mean one stream across tabs on the tested address in one browser context. |
| Practitioner | F10 Probe scheduling not reproducible | SHOULD | FIXED in prose, not pseudocode: navigation waits only for the response to begin, then 1.5 s between tabs, a 4 s settle, sequential requests, and each abort timer starting at send. All re-checked against the probe script. |
| Practitioner | F11 Fallback failure attributed to the API; "kept the dashboard working" | SHOULD | FIXED: now "the plain-http page lacked it, so every tab took the per-tab fallback". "Kept the dashboard working" was removed. Secure contexts are given as examples ("such as HTTPS pages and localhost"). |
| Practitioner | F12 Speedup lacks comparable load conditions; load metric undefined | SHOULD | FIXED: defined as the one-minute load average on a 24-thread host (thread count checked on the host), with the load attached to each timing and the like-for-like comparison given (see evidence F5b). |
| Practitioner | F13 The brief treated as evidence against the old cause | SHOULD | FIXED: the old defect is now described as fixed and outside the October measurement's scope, with the statement that it did not re-count connections. The sources line says "set aside", not "ruled out". |
| Privacy | F1 Chat turns quoted; markers would be published; tolerance clause is a dignity issue | MUST | FIXED: both quotations and the tolerance clause were removed (see evidence F1). |
| Privacy | F2 Second redacted quote used as evidence | MUST | FIXED: the sentence was deleted. |
| Privacy | F3 Names the personal browsers in use | SHOULD | FIXED: now "the address in daily use", with no browser names. |
| Privacy | F4 Reveals network layout (tailnet, the specific HTTPS front) | SHOULD | FIXED (option A): now "a private-network IP" and "an HTTPS address served by a reverse proxy". The how-to bullet says "LAN or VPN IP". |
| Privacy | F5 "Seats" is unexplained internal jargon | SHOULD | FIXED: "agent-status endpoint" throughout. |
| Privacy | F6 "Passed every check" hides QA gaps | SHOULD | FIXED: the heading is now "The fix that passed QA". The defects caught before each ship are stated, including the round-2 double-stream defect. Internal reviewer ids were left out. |
| Privacy | F7 Framing centres one person's habits and machine; summary and body inconsistent | NIT | FIXED: "Coleoid's web dashboard is normally kept open in several browser tabs", and the summary and body now both say "the address in daily use". |
| Privacy | F8 "Load 24" uninterpretable | NIT | FIXED: one-minute load average on a 24-thread host. |
| Privacy | F9 Empty reserved note section with a pipeline comment | NIT | FIXED: the section and comment were removed. The revision instructions also say not to include such a section. |

### Open questions
- No 8-tab probe has been run on the plain-http address since 1 November, at any load. The post says so. Whether eight tabs hold up there under heavy load is unknown.
- Whether hidden tabs now make no requests after the November polling-to-push work is unmeasured, as the post says.
- The probe never ran at exactly six tabs. The six-tab edge rests on Chromium's documented per-host limit and the observed six open streams, not on a six-tab run.
- The record does not say which of the ten outstanding requests in round 2 held connections, so the round-2 explanation remains the most likely one, not a traced one.

### Edits after the final check
- Required: the "Later work bears on that" paragraph left out the 14 November reading of about 30 seconds for the chat list, which made the post-1-November evidence one-sided. Changed: added after the 7 November sentence: "On 14 November, with the host under heavy automated load, a chat-list request took about 30 seconds even with almost no traffic from dashboard tabs." Re-checked against the record (30.5 s, under automation load). The checker's suggested ending, "even with no dashboard tabs open", was not used word for word. The record shows the desktop browsers closed, but a small number of dashboard requests from another device in the same window, so "almost no traffic from dashboard tabs" is the accurate version. Whose browsers were closed is not mentioned.
- Optional NIT: the byline used the internal "seat" jargon. Changed: "drafter seat" / "reviser seat" became "drafter" / "reviser".
