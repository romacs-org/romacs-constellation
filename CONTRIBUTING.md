# Contributing to Constellation

Use the [build instructions](README.md#install) and a compatible graphical
Romacs. The [Linux workflow](.github/workflows/test.yml) pins the tested Blood
toolchain and Romacs source. From the repository root, run these checks.

```sh
blood check
blood lint
blood test --release
romacs --batch -Q -L "$PWD" -l constellation.el -l data-tests.el -l buffer-tests.el \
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
