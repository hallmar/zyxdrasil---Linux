# contributing to Zyxdrasil for Linux

issues and pull requests for the Linux framework are welcome here, in this repository.

## how it was made

this repository is the framework that runs Zyxdrasil on Linux. it descends from earlier
ports of norns to desktop computers (see the credits in [readme.md](readme.md)). its own
layer (the window, audio routing, other apps as input, the plugin, the packaging: mostly
`linux/` and `matron/src/platform/linux/`) was written with an AI coding assistant, steered
and tested by a person. the norns core (matron, crone, softcut, the lua side) is the work of
monome and the norns contributors, written by humans; the framework changes it as little as
it can.

## what goes where

- the framework (installing, starting, the window, audio, the plugin): the
  [issues](../../issues) here. please not on lines or at monome: they have nothing to do
  with it.
- the Zyxdrasil script itself (its pages, sounds, helpers): its own repository,
  [hallmar/zyxdrasil](https://github.com/hallmar/zyxdrasil). this repository ships a copy of
  it in `zyxdrasil/`, imported unchanged (see [BUILDING.md](BUILDING.md)), so a fix to the
  script goes there first.
- a fix to the norns core that is not about Linux on a PC belongs upstream, at
  [monome/norns](https://github.com/monome/norns), written and sent by you under their
  guidelines ([contributing-norns.md](contributing-norns.md)), including their rules on code
  assistants. please don't send code from this framework there.

## pull requests here

- say what it fixes and how you tested it: which distribution, which hardware
- keep it small and readable
- the tests are in `linux/tests/` (see [BUILDING.md](BUILDING.md))

contributions are under the GPL-3.0, like the rest.
