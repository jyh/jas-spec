# jas-spec: features of the jas editor, written again from a specification

This repository is an experiment on [jas](https://github.com/jyh/jas), a
vector-illustration editor. It is a copy of jas in which the code of a feature
is removed, and an AI agent then writes the feature again from a written
interaction specification, so that the result can be compared with the original.

It is not the home of the editor. To try jas, cite it or report a bug in it, go
to [jyh/jas](https://github.com/jyh/jas). The web demo at
[jyh.github.io/jas](https://jyh.github.io/jas/) is built from that repository
and does not contain the features written again here. The paper, *Jas: AI-Paired
Engineering as a Revival of N-Version Programming*
([arXiv 2606.07828](https://arxiv.org/abs/2606.07828)), describes jas and names
jyh/jas as its artifact.

## The features

State on 22 December 2026. Dates are UTC.

| Feature | Code removed | Written again | State |
|---|---|---|---|
| Layers panel tree, in the Swift (Mac) app | commit [`4c5ae8211`](https://github.com/jyh/jas-spec/commit/4c5ae8211), 1 November | the tree, [#2](https://github.com/jyh/jas-spec/pull/2), merged 15 November; renaming, search, drag and drop, [#5](https://github.com/jyh/jas-spec/pull/5), 16 November; menus and isolation mode, [#7](https://github.com/jyh/jas-spec/pull/7), 16 November; previews and breadcrumb, [#16](https://github.com/jyh/jas-spec/pull/16), 22 November | on `main` |
| Boolean operations, in the Rust and Swift apps | in [#23](https://github.com/jyh/jas-spec/pull/23), 30 November | in [#23](https://github.com/jyh/jas-spec/pull/23), four passes, 2 to 8 December | open draft, not merged |
| Viewport (zoom, pan and fit), in the Rust and Swift apps | in [#41](https://github.com/jyh/jas-spec/pull/41), 22 December | not yet | a measurement, closed without a merge; the code without the feature is on the branch [`spec/viewport-excised`](https://github.com/jyh/jas-spec/tree/spec/viewport-excised) |

The Rust app keeps jas's own Layers panel. The Layers work added two pieces of
Rust, each written by an agent from a specification: `move_elements`, the
operation that the Swift app's new drag and drop uses
([#5](https://github.com/jyh/jas-spec/pull/5)), and the expression function
`tree_rows_at` ([#7](https://github.com/jyh/jas-spec/pull/7)).
[#6](https://github.com/jyh/jas-spec/pull/6) and
[#8](https://github.com/jyh/jas-spec/pull/8) followed corrections to the
specification of `move_elements`, in both apps, and
[#22](https://github.com/jyh/jas-spec/pull/22) added tests for it.

The pull requests have their own words for this. The *excision* is the removal
of a feature's code, the *synthesis* is the writing of it again, a *slice* is a
part of a feature, a *port* is the app in one language, and the *control* is the
original.

## What the agents worked from

The pull requests give the account below. It is their account: this repository
holds no logs of the agents' runs. A "shell" is an app's own user-interface code.

- [#2](https://github.com/jyh/jas-spec/pull/2): the agent had the interaction
  specification, the shared YAML in `workspace/`, `transcripts/`,
  `docs/TESTING.md` and 21 test scripts, and "no access to the existing shells".
- [#5](https://github.com/jyh/jas-spec/pull/5): the agent "did not read the
  existing shells". The agent that wrote `move_elements` in Rust "never saw the
  Swift implementation".
- [#16](https://github.com/jyh/jas-spec/pull/16): "one blinded synthesis pass".
- [#7](https://github.com/jyh/jas-spec/pull/7) and
  [#23](https://github.com/jyh/jas-spec/pull/23) name the specifications that the
  agents wrote from. They do not say whether the removed code was kept from them.

## The original, for comparison

The plan, as [#2](https://github.com/jyh/jas-spec/pull/2) states it for the first
part of the Layers panel, is to run the same scripts on the new version and on
the original, and to class each disagreement. Two branches serve as the original:

- [`spec/control`](https://github.com/jyh/jas-spec/tree/spec/control) is jas at
  the commit that was copied, `c31178b9`.
- [`spec/m9-control`](https://github.com/jyh/jas-spec/tree/spec/m9-control)
  ([#17](https://github.com/jyh/jas-spec/pull/17), open draft) is the same with
  three later fixes from jas.

## What is not here

- The interaction specifications. Comments in the Swift code name three of them
  (`spec_inputs/LAYERS-S1-interaction-spec.md`, and S2 and S3), but the files are
  not in this repository.
- The test scripts for the Layers panel.
- A report of the comparison.

## Run the apps

The rewritten Layers panel is in the Swift app.

Swift, on macOS 13 or later, with a recent Swift toolchain:

```bash
cd JasSwift
swift run Jas
```

Rust, in the browser, with a recent Rust toolchain and the Dioxus CLI (`dx`):

```bash
cd jas_dioxus
dx serve
```

The Python and OCaml apps are frozen at the tag
[`five-port-parity`](https://github.com/jyh/jas-spec/tree/five-port-parity),
which this repository also has. To run one, check out the tag
(`git checkout five-port-parity`), then run `python jas_app.py` in `jas/`, or
`./run.sh` in `jas_ocaml/`. The jobs `python-canary` and `ocaml-canary` in
[`.github/workflows/test.yml`](.github/workflows/test.yml) test that tag and show
the packages that each one installs. On `main`, part of the Python code has
changed since the tag, because the live reference interpreter shares it
([POLICY.md](POLICY.md) §1).

## How it was copied, and what has changed

The copy has the history of jas up to commit
[`c31178b9`](https://github.com/jyh/jas/commit/c31178b9) (30 October 2026). jas
has gone on since then, and this repository does not follow it. On `main`, the
changes since that commit are:

- the Layers work above, with the shared YAML, the schema text, the reference
  interpreter's `tree_rows_at` and the tests that go with it;
- three later code fixes taken from jas
  ([#9](https://github.com/jyh/jas-spec/pull/9),
  [#14](https://github.com/jyh/jas-spec/pull/14),
  [#15](https://github.com/jyh/jas-spec/pull/15)) and parts of its later YAML
  ([#3](https://github.com/jyh/jas-spec/pull/3), which also declares
  `move_elements` for this experiment, and
  [#7](https://github.com/jyh/jas-spec/pull/7));
- the repository's checks on commits and text, and one check of the Layers type
  filter that is skipped here ([#1](https://github.com/jyh/jas-spec/pull/1));
- two documentation fixes ([#30](https://github.com/jyh/jas-spec/pull/30)), and
  this page.

The documents at the top of the tree, such as [ARCH.md](ARCH.md),
[POLICY.md](POLICY.md) and [CONTRIBUTING.md](CONTRIBUTING.md), come from jas. They
describe jas, not this experiment.

## Everything else

[jas's own page](https://github.com/jyh/jas#readme) describes the editor: what it
does, how it is designed, how it is tested, and the paper.

## License

Apache License 2.0. See [LICENSE](LICENSE).
