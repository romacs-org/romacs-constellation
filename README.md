# Constellation

Explore your Gnosis notes and the books they cite in a [Romacs](https://github.com/romacs-org/romacs) buffer.
Follow a citation back to the notes that share it, or pick two notes and see the shortest path between them.

![Searching for Gaia, tracing a path to Orion and exploring its neighbors in the Constellation buffer](docs/constellation.gif)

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

Turquoise circles are notes and amber diamonds are Library items.
Larger stars have more links. Constellation counts incoming and outgoing
links across the whole graph, even in a local view. Size grows logarithmically
so a very popular note still leaves room for its neighbors.

The glow gets brighter as links accumulate. At 50 links, a star’s title
gets priority even when you zoom out. Smaller clusters get a title where
there’s room. Hover to reveal any title.

Arrowheads and travelling lights show the direction of highlighted links. At busy
hubs, crowded arrows move farther out along their links to keep the center clear.
Local views and paths follow links in either direction.

| Action | Result |
| --- | --- |
| Hover or click | Inspect a node or keep it selected |
| Click empty space | Clear the selection and trace while keeping the camera in place |
| Drag a node or the background | Move a node or pan the view |
| Mouse wheel | Zoom around the pointer |
| `/` | Find a title with Romacs completion and fly to it |
| `1`, `2` | Limit the view to one or two links from the selection |
| `0` | Clear the selection and trace, then fit the whole graph |
| `g` | Fit the current view and track its bounds |
| `t` | Start a trace from the selection, then click or search for a destination |
| `t` again | Clear the trace |
| `SPC` | Pause or resume the force layout and light pulses |
| Double-click or `RET` | Visit the note or Library item in Romacs |
| `q` | Close the buffer and its service |

Return to `*Constellation*` with the buffer switcher after visiting a node.
Search or zoom into a dense region to reveal more names. The layout gradually
settles. Dragging a node starts it moving again. Highlight pulses last three seconds.

## How it works

The [Blood service](main.blood) computes the layout, finds paths, handles
gestures and paints each frame on the CPU. It calls Pango and Cairo for text.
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
control line and 3840 × 2160 pixels. Repulsion samples up to 24 neighbors per
nearby grid cell. Positions in crowded layouts are approximate.

## Development

[Build and test instructions](CONTRIBUTING.md) · [Reporting a security issue](SECURITY.md) · [GPLv3](LICENSE)
