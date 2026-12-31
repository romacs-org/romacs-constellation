# Contributing to Constellation

Use the [build instructions](README.md#install) and a compatible graphical
Romacs. The [Linux workflow](.github/workflows/test.yml) pins the tested Blood
toolchain and Romacs source. From the repository root, run these checks.

```sh
blood check
blood lint
blood test --release
romacs --batch -Q -L "$PWD" -l constellation.el \
  -l leukocytes/elisp/data-tests.el -l leukocytes/elisp/buffer-tests.el \
  --eval '(ert-run-tests-batch-and-exit "^constellation-")'
```

For changes to interaction or rendering, run `M-x constellation-demo` in a
graphical session. Drag a node, trace from Gaia to Orion, switch between the
local and full views, resize the window and quit. Batch tests exercise the
adapters but cannot draw a surface.

Keep graph logic and rendering in Blood. Keep Romacs integration in Elisp.
Include a regression test for behavior changes. For a bug report, include the
smallest reproduction you can make with the demo, the Blood version and the
Romacs revision. Use synthetic data for screenshots and test fixtures.

## Source layout

[erythrocytes/](erythrocytes/) contains the Blood service. Its directories
share the `stars` namespace and the root [package.blood](package.blood).

| Directory | Responsibility |
| --- | --- |
| [graph/](erythrocytes/graph/) | Graph data, layout, paths and discovery |
| [interaction/](erythrocytes/interaction/) | Input, selection, navigation and camera movement |
| [rendering/](erythrocytes/rendering/) | Markers, links, routing and colors |
| [labels/](erythrocytes/labels/) | Text measurement, caption placement, legend and status |
| [service/](erythrocytes/service/) | Requests, sockets and shared frames |

[leukocytes/](leukocytes/) mirrors those directories. For a new Blood module,
keep its relative path and add `_tests` before the extension. For example,
[graph/discovery.blood](erythrocytes/graph/discovery.blood) pairs with
[graph/discovery_tests.blood](leukocytes/graph/discovery_tests.blood).
Run `blood test --list` from the package root to check discovery.

The Romacs adapter stays at the repository root so one load path suffices.
Its ERT tests live in [leukocytes/elisp/](leukocytes/elisp/).
