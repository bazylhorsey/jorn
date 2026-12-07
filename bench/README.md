# Benchmarks

`run.ts` renders the same table of rows with Jorn and with elm/html, through
the cases framework benchmarks usually measure: creating, replacing, updating,
selecting, swapping, removing, appending, clearing and reversing rows.
`server.ts` measures what a session of the server runtime costs, which its
limits are set by ([below](#the-server)).

```sh
npm install --no-save playwright
npx playwright install chromium
node bench/run.ts               # 10 runs of every case
node bench/run.ts 5 swap clear  # 5 runs of the cases whose names have these in them
```

`run.ts` compiles the apps in [`elm/`](elm) with the `elm` in `node_modules`,
serves them on a local port and drives them in headless Chromium.

## What's measured

Both apps share their model and `update` ([`Rows.elm`](elm/src/Rows.elm)) and
differ only in their views: [`JornRows.elm`](elm/src/JornRows.elm) renders a
keyed `tbody` with Jorn, [`HtmlRows.elm`](elm/src/HtmlRows.elm) with
`Html.Keyed`. Each also runs with every row in a memo: `Element.memo` on the
row's id, label and whether it's selected, and `Html.Lazy.lazy2` on the row and
whether it's selected.

Each case runs on a fresh page. The page is set up first, for example with
1,000 rows, then a button is clicked, and the time is how long the page's main
thread was busy from the click until two frames after the table shows the
result: script, style, layout and paint, as Chromium counts them (the
`TaskDuration` metric of the DevTools protocol). The tables give the median.
A fresh page means the code hasn't been optimized by the JavaScript engine yet,
as on a real first click.

## Results

Median main thread time over 10 runs, in milliseconds, in Chromium 158.0.8127.36.

| Case | Jorn | Jorn, rows in memo | elm/html | elm/html, rows in lazy |
|---|--:|--:|--:|--:|
| create 1,000 rows | 93.0 | 101.2 | 66.9 | 62.6 |
| replace 1,000 rows | 92.9 | 100.1 | 62.3 | 62.2 |
| update every 10th row | 38.0 | 33.9 | 32.1 | 21.8 |
| select a row | 17.5 | 8.5 | 12.9 | 3.4 |
| swap rows | 38.7 | 29.4 | 21.6 | 10.5 |
| remove a row | 29.1 | 19.6 | 23.6 | 12.7 |
| create 10,000 rows | 799.9 | 813.7 | 623.9 | 594.8 |
| append 1,000 rows | 115.5 | 93.2 | 74.8 | 64.2 |
| clear 1,000 rows | 9.5 | 11.8 | 8.4 | 8.9 |
| reverse 1,000 rows | 92.1 | 88.5 | 68.1 | 64.4 |
| reverse 10,000 rows | 873.5 | 768.6 | 559.4 | 513.5 |

## Reading them

Jorn takes between 1.1 and 1.8 times as long as elm/html. Jorn is a pure Elm
package: its view is diffed in Elm, the patches cross a port as JSON, and a
small patcher in the page applies them. elm/html does both in its runtime's
JavaScript. So each change costs Jorn more, and the difference shows most where
many elements are created: every new element is built in Elm, encoded, and then
created in the page.

Where a change touches a few rows, Jorn is within 6 milliseconds of elm/html.
Attributes that are the same as last time are compared one by one and skipped,
and children whose keys didn't change at either end of a list are diffed in
place, so selecting, updating, removing and clearing rows do little more than
walk the table.

Keyed children are matched by sorting their keys, and placed with a longest
increasing run and a Fenwick tree, so reordering n children takes O(n log n),
and the rows that move are the fewest there can be. Swapping two rows far apart
still sorts and places every row between them, which is why it's the case
furthest behind.

Rows in a memo aren't built or diffed while their dependencies stay the same,
so selecting, swapping or removing one of 1,000 rows takes between a half and
three quarters of the time it takes without. Creating rows takes a little
longer, since each memo encodes its dependencies to compare them next time.

## The server

```sh
node bench/server.ts        # 1,000 idle sessions, and 200 busy ones
node bench/server.ts 5000   # 5,000 and 1,000
```

`server.ts` compiles the todos example with `--optimize` and runs it with
`attach` in a server process of its own, so the pages' side isn't counted.
Pages join with 20 todos and talk to it over websockets.

CPU is the server process's time while one page types in the new todo's
field: as fast as its socket takes the events, and then at steady rates for
five seconds each. Memory is the server's heap and the memory outside it,
like socket buffers, after garbage collection, divided by the sessions. Idle
sessions have only mounted. Busy ones have each been sent 300 frames, so they
keep as many messages to replay (256) and views to route events with (32) as
they ever do.

Last, twice as many pages as the machine has cores join with 2,000 todos
each, so every frame is a big diff, and type 1,000 events a second for five
seconds, next to a page with 20 todos that types once every 100 ms. That runs
with every session on the main thread, and then in worker threads, one for
each core. The frames the busy pages get are the server's throughput, and
how long the quiet page waits for each of its frames is what a busy session
costs the others.

Node 22.23.5 on Linux, with 4 cores of a 2.1 GHz Xeon:

| What the pages do | What it costs the server |
|---|---|
| 20,000 input events, as fast as they come | 17 µs each |
| 60 input events a second | 3.6% of a core, with 59 frames a second |
| 250 input events a second | 5.7% of a core, with 63 frames a second |
| 1,000 input events a second | 6.3% of a core, with 63 frames a second |
| 1,000 sessions, idle | 79 KiB each, 79 KiB of it in the JavaScript heap |
| 200 sessions, busy, after 300 frames each | 227 KiB each, 227 KiB of it in the JavaScript heap |
| 8 pages with 2,000 todos typing 1,000 events a second, on the main thread | 234 frames a second in all; a page with 20 todos waits 36 ms for its frame, 57 ms at the 95th percentile |
| 8 pages with 2,000 todos typing 1,000 events a second, in 4 worker threads | 488 frames a second in all; a page with 20 todos waits 6 ms for its frame, 21 ms at the 95th percentile |

The pages run on the same four cores as the server. Eight pages at one frame
every 16 ms come to about 500 frames a second, so the worker threads give
them nearly all they ask for, and on one thread they get half.

A session renders at most one frame every 16 ms, and frames cost more than
the events that cause them, so a page sending 1,000 events a second costs
about what one sending 250 does. That's why `attach` limits a page to 1,000
messages a second unless you set another rate: it's well above what pages
send, and low enough that the events cost no more than the frames. It sets
no other limits unless you do, and these figures are for setting yours:
4,000 sessions as busy as these take under 1 GiB.
