# autolith-rewind

An [Autolith](https://github.com/lambda-symbolics/autolith) lode for rewinding, forking, and browsing conversation trees.

This lode is written for Autolith 0.85.0 and uses internal functions that may change in other versions.

## Setup

Declare the lode in `~/.config/autolith/init.lisp`:

```lisp
(declare-lode :system "autolith-rewind" :source '(:file "/path/to/autolith-rewind/"))
```

Load the terminal half in `~/.config/autolith/tui.lisp`:

```lisp
(load "/path/to/autolith-rewind/client.lisp")
```

## Usage

- `(tree)`, or Escape twice with an empty input box, lists your messages and branches so you can go back to one.
- `(fork)` copies the conversation into a new channel and opens it.

Rewinding stops the current turn but won't undo file changes (for now). The model won't be able to access rewound messages with the history tool.

## Development

```lisp
(asdf:test-system "autolith-rewind")
```
