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

Median main thread time over 5 runs, in milliseconds, in Chromium 158.0.8127.88.

| Case | Jorn | Jorn, rows in memo | elm/html | elm/html, rows in lazy |
|---|--:|--:|--:|--:|
| create 1,000 rows | 74.9 | 88.2 | 60.9 | 61.1 |
| replace 1,000 rows | 76.9 | 80.9 | 58.8 | 76.2 |
| update every 10th row | 39.5 | 26.1 | 29.5 | 21.4 |
| select a row | 20.2 | 6.5 | 14.1 | 3.3 |
| swap rows | 27.5 | 19.7 | 18.5 | 11.6 |
| remove a row | 36.6 | 17.6 | 22.2 | 13.1 |
| create 10,000 rows | 679.5 | 689.9 | 585.9 | 587.9 |
| append 1,000 rows | 140.5 | 92.9 | 87.5 | 68.3 |
| clear 1,000 rows | 6.8 | 6.9 | 8.4 | 7.5 |
| reverse 1,000 rows | 67.0 | 52.4 | 57.6 | 56.3 |
| reverse 10,000 rows | 637.2 | 550.2 | 585.4 | 509.2 |

## Reading them

Since 2.0, a Jorn app in the page draws with elm/virtual-dom, as elm/html does.
Each frame, Jorn's view is turned into elm/virtual-dom's nodes, and
elm/virtual-dom diffs those and patches the page. That turning is what Jorn
does on top of elm/html, about 6 milliseconds for a table of 1,000 rows, and
the garbage it leaves. So creating and reordering many rows takes 1.1 to 1.25
times as long as elm/html, and changing a few of 1,000 rows 1.4 to 1.6 times as
long, since the whole table is turned again.

Rows in a memo aren't built or turned while their dependencies stay the same:
the program hands elm/virtual-dom the very node it drew last time, which it
skips without looking inside. With memos, changing a few of 1,000 rows takes
about as long as elm/html without `Html.Lazy`, or less, and 1.2 to 2 times as
long as with it.

## Where the time goes

`profile.ts` runs the same cases with Chromium's CPU profiler on, and splits
each case's main thread time by the code it was spent in: the view, Jorn's
diff, building Jorn's nodes, encoding patches, the patcher in `jorn.js`, and
elm/virtual-dom's diff, rendering and patching.

```sh
node bench/profile.ts                 # 5 runs of every case
node bench/profile.ts 3 select swap   # 3 runs of the cases with these in their names
```

Set `CHROMIUM` to a browser's executable to use it instead of Playwright's,
with this and with `run.ts`. The profiler adds a cost of its own, so its
totals run higher than `run.ts`'s.

Before 2.0, Jorn diffed its views in Elm and patched the page from
`jorn.js`. Median of 5 runs then, in milliseconds, of script time only:

| Case | Where Jorn's time goes | Jorn's script | elm/html's script |
|---|---|--:|--:|
| create 1,000 rows | building nodes 17, encoding 10, `jorn.js` 20, garbage collection 18 | 86 | 32 |
| select a row | diff 13, building nodes 4, garbage collection 5 | 27 | 16 |
| swap rows | diff 29, building nodes 6, garbage collection 7 | 49 | 17 |
| reverse 1,000 rows | diff 45, `jorn.js` 15, building nodes 7, garbage collection 8 | 81 | 22 |

Passing the patches through the port costs next to nothing: a port takes a
`Value` as it is, without turning it into a string. What costs is doing the
work twice in two forms. On creation, Jorn builds its nodes, encodes them and
then builds the DOM from the encoding, where elm/html builds the DOM from its
nodes. On a change, Jorn's diff in Elm takes three to nine times as long as
elm/virtual-dom's in JavaScript. That's why 2.0 draws with elm/virtual-dom.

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

Node 22.23.5 on Linux, on a 2.1 GHz Xeon:

| What the pages do | What it costs the server |
|---|---|
| 20,000 input events, as fast as they come | 18 µs each |
| 60 input events a second | 5.2% of a core, with 59 frames a second |
| 250 input events a second | 8.0% of a core, with 63 frames a second |
| 1,000 input events a second | 8.9% of a core, with 63 frames a second |
| 1,000 sessions, idle | 80 KiB each, 79 KiB of it in the JavaScript heap |
| 200 sessions, busy, after 300 frames each | 227 KiB each, 227 KiB of it in the JavaScript heap |

A session renders at most one frame every 16 ms, and frames cost more than
the events that cause them, so a page sending 1,000 events a second costs
about what one sending 250 does. That's why `attach` limits a page to 1,000
messages a second unless you set another rate: it's well above what pages
send, and low enough that the events cost no more than the frames. It sets
no other limits unless you do, and these figures are for setting yours:
4,000 sessions as busy as these take under 1 GiB.
