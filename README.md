# Constellation

Explore your Gnosis notes and the books they cite in a [Romacs](https://github.com/romacs-org/romacs) buffer.
Follow a citation back to the notes that share it, or pick two notes and see the shortest path between them.

![Earlier demo of tracing a path from Gaia to Orion](docs/constellation.gif)

**Try the astronomy demo** with `M-x constellation-demo`. Search for **Gaia** with `/`,
press `t`, then search for **Orion**. The violet line traces the connection.
Press `1` for Orion’s immediate neighbors and `0` to see the whole sky again.
The demo needs no database and never opens files.

## Install

Constellation is experimental. It runs on **x86-64 Linux** with a graphical
Romacs build. Use [the tested Romacs beta revision](https://github.com/romacs-org/romacs/tree/3b30d58b2ef51e90c9410d48d991c617f1cef583)
or a compatible build with `romacs-service`, surface-frames v1, `romacs-link`
and `gnosis-nodes-visit`. The Romacs 0.4.0 release lacks the last two APIs.

Use [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25)
with its bundled standard library, Clang 16 or newer, and the development
packages for Pango, Cairo and GObject. On Ubuntu 24.04, install the native
dependencies and build the graph service with the following commands.

```sh
sudo apt-get install build-essential clang pkg-config libcairo2-dev libpango1.0-dev libglib2.0-dev fonts-noto-core
git clone https://github.com/romacs-org/romacs-constellation.git
cd romacs-constellation
mkdir -p bin
blood build --release -o "$PWD/bin/constellation"
```

Add the checkout to your Romacs `init.el`, adjusting the path to your clone.

```elisp
(use-package constellation
  :load-path "~/src/romacs-constellation"
  :commands (constellation constellation-demo))
```

Run `M-x constellation` for your current Gnosis index. The graph starts with
every indexed note and every resolved Library source it cites. Run the command
again to read a fresh snapshot. Constellation never rebuilds the index on startup.

## Explore

Each circle is a note. Each amber diamond is a Library item. Every line
represents a link in the snapshot. Notes with many links have larger markers.
Links pull their endpoints closer as the map settles. Tags play no part in
the layout. Two notes that look close together can still be many links apart.

**Follow a link.** Hover over a note. Blue arrows come from items that
link to it. Green arrows go to the items it links to. For up to 12 links,
the map also labels neighbors where there is room. **From** marks a
backlink, **To** an outgoing link, and **Both ways** a reciprocal pair.
Click the starting marker before moving across other notes. While its
direction labels are visible, they stay active. Click a label to select
its destination or double-click to open it. Unpinned labels wait for
wheel zoom to settle.

**Find an unexpected path.** Press `r` with nothing selected to start
from a random note that can reach another note. With a selection, `r`
starts there. Press it again for another draw from the same origin.
The draw favors less connected notes and increases the weight with
distance up to three links. Longer paths are still eligible.

**Measure distance.** Select an item, press `t`, then click a destination
or find it with `/`. The violet trail shows a shortest path through the
whole snapshot. Each link counts as one step in either direction, including
links to Library items. Arrows always show the recorded direction.
Press `]` to begin at the origin or `[` to step back from the destination.
Use either key to continue along the path. Press `RET` to open the
current step, then return to `*Constellation*` to pick up the trail.

**Look for a missing link.** Select a note and press `m`. Constellation
looks for another note exactly two links away, with no direct link in
either direction. **Start** and **Link?** mark the two notes to compare.
The shared item can be a note or a Library source. The draw favors less
widely shared intermediaries. If the pair shares several items, the map
shows the same shortest path as a manual trace, which may go through a
different item. During a trace, `m` and `r` both use the trace origin.
Random draws can repeat.

For example, imagine the path **Sekiro → Ashina ← Sengoku history**.
The two notes both link to Ashina. Press `[` and `RET` to read that
note. Does it explain a connection worth writing down, or is the name
the only thing they share? A possible link is a prompt to investigate.
Constellation draws only the two recorded links and leaves your notes
and index unchanged.

| Action | Result |
| --- | --- |
| `/` | Find a note or Library item by title |
| `r` | Draw a path to a random reachable note |
| `m` | Look for a possible direct link through a shared item |
| `t` | Set the selection as the trace origin, or clear a trace |
| `[`, `]` | Inspect the preceding or following item on the path |
| Double-click or `RET` | Visit an item in Romacs |
| `1`, `2` | Show items within one or two links of the selection |
| `0` | Clear the selection and trace, then fit the whole graph |
| `g` | Fit the current view |
| Mouse wheel | Zoom around the pointer |
| Drag a marker or the background | Move an item or pan the view |
| Click empty space | Clear the selection and trace and leave a local view |
| `SPC` | Pause or resume settling and link pulses |
| `q` | Close the buffer and its service |

Local views spread neighbors around the selection. Moving an item there
leaves its overview position intact. A local view can hide part of a path
without changing its distance. Stepping along the path returns to the
full graph.

## How it works

The [Blood service](erythrocytes/service/main.blood) computes the layout, finds
paths, handles gestures and paints each frame on the CPU. It calls Pango and
Cairo for text.
The [Elisp adapter](constellation-buffer.el) owns the buffer, completion, child
lifetime and visits. Romacs displays the graph as a live surface inside the buffer.

The [index reader](constellation-data.el) reads Gnosis schemas 13 and 14.
It leaves out journals, missing destinations and exact page locations.
Long titles are shortened. The local service receives display titles, node kinds,
numeric edges, view dimensions and input over a private Unix socket.
File paths and database IDs stay in Lisp. A separate socket carries the surface
protocol. Blood passes one sealed shared-memory region to Romacs and waits for
each frame acknowledgement before writing the next frame.

A session has one active graph. Limits are 50,000 nodes, 100,000 links, 16 MiB per
control line and 3840 × 2160 pixels. The layout starts from recorded links and
uses a spatial grid to bound repulsion in crowded areas.

## Development

[Erythrocytes](erythrocytes/) carry the implementation.
[Leukocytes](leukocytes/) protect it through tests.
Both trees follow the same [source layout](CONTRIBUTING.md#source-layout).

[Build and test instructions](CONTRIBUTING.md) · [Reporting a security issue](SECURITY.md) · [GPLv3](LICENSE)
