# contributing to Skuld

issues and pull requests for Skuld are welcome here, in this repository.

## how it was made

Skuld is a fork of [Verdandi](https://github.com/ha1dcre/verdandi), the macOS port of norns.
the port's own layer (the device window, audio routing, other apps as input, the plugin, the
packaging: mostly `linux/` and `matron/src/platform/linux/`) was written with an AI coding
assistant, steered and tested by a person. the norns core (matron, crone, softcut, the lua
side) is the work of monome and the norns contributors, written by humans; the port changes
it as little as it can.

## what goes where

- Skuld bugs, questions and ideas: the [issues](../../issues) here. please not on lines, at
  monome or at Verdandi: they have nothing to do with this fork.
- a fix to the norns core that is not about Linux on a PC belongs upstream, at
  [monome/norns](https://github.com/monome/norns), written and sent by you under their
  guidelines ([contributing-norns.md](contributing-norns.md)), including their rules on code
  assistants. please don't send code from this port there.

## pull requests here

- say what it fixes and how you tested it: which distribution, which hardware
- keep it small and readable
- the tests are in `linux/tests/` (see [readme-linux.md](readme-linux.md))

contributions are under the GPL-3.0, like the rest.
