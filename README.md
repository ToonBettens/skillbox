# skillbox

A small package system for SKILL++ in Cadence Virtuoso, with a set of packages ("boxes")
for lists, math, bounding boxes and layout editing. PDK-independent; developed and tested
with IC25.1.

## Why boxes

SKILL has a single global namespace: every `procedure` and every variable set outside a
`let` is visible to all code in the session, your own, the PDK's and Cadence's. Libraries
usually cope with long name prefixes, and a name clash silently replaces the other
definition.

A box is a package: one object (a disembodied property list) whose properties are its
functions, called as `Box->fn(...)`. Its functions stay inside the box, so they can have
short, plain names (`Layout->createPin`, `List->filter`) without clashing with anything.
`boxImport` works like an import: it loads a box once, keeps it in a registry and returns
it, and boxes import the boxes they depend on themselves. You pick the name you bind it
to. Apart from the registry functions (`boxImport`, `boxGet`, ...), skillbox adds hardly
any global names.

## Use

Clone the repo anywhere. Load it from your `.cdsinit`, a library's `libInit.il` or the
CIW, then import the boxes you need:

```skill
unless(boundp('skillboxLoaded) load("/path/to/skillbox/skillbox.ils"))
Layout = boxImport("Layout")
Sg     = boxImport("SnapGrid")
```

No `setSkillPath` needed: `skillbox.ils` remembers its own folder and loads boxes from
there. Importing a box that is already loaded returns it, so every library or script can
import what it uses.

## Boxes

| Box | Usual handle | Contents |
|---|---|---|
| `List` | `List` | list helpers: head, tail, nth, append, remove, filter, slice, zip, flatten, range, ... |
| `Math` | `Math` | number checks, rounding, clamp, sum, gcd/lcm, mean/median, perm/comb, ... |
| `Bbox` | `Bbox` | bounding boxes: edges, corners, center, size, fromObjects, union, intersect, expand, translate, ... |
| `Layout` | `Layout` | createArray, createViaArray, createViaAuto, createPin, flatten, snapshot, nudge, startWithoutInfix, stepWireWidth |
| `SnapGrid` | `Sg` | snap grids (snapPatternDefs) and named modes: create, activate, show, applyMode, cycleMode |
| `Mpt` | `Mpt` | multi-patterning on Virtuoso's coloring engine: engine settings, setColor, cycle, recolor, lock, check |

Each function is documented in its `box.ils`: purpose, arguments with types, return value.

Registry (`skillbox.ils`): `boxImport(name [?reload t])`, `boxGet(name)`,
`boxRegister(name box)`, `boxClear(name)`, `boxList()`.

## Tests

Each box with unit tests has a `<Box>/test.ils` (List, Math, Bbox). Load one after
`skillbox.ils`, in the CIW or a script; a failing check raises an error:

```skill
load("/path/to/skillbox/List/test.ils")
```

The other boxes (Layout, SnapGrid, Mpt) work on cellviews and techfiles, and are tested
against a real or fake PDK outside this repo.

## Writing your own box

`<Name>/box.ils` builds one object, fills it with functions and registers it:

```skill
List = boxImport("List")           ; boxes this one uses

Foo = list(nil)

;------------------------------------------------------------------
; Foo->double(x)
;
; Double a number.
;
; Arguments:
;   x : number - Value to double.
;
; Returns:
;   number - 2 * x.
;------------------------------------------------------------------
Foo->double = lambda((x)
  let((y)
    y = 2 * x
    y
  )
)

boxRegister("Foo" Foo)
```

- **Wrap every function body in `let(...)`** and declare each variable it sets: an
  undeclared variable set inside a lambda becomes a global.
- Give every function a doc header (purpose, arguments with types, return value).
- Unit tests go in `<Name>/test.ils`.
- Keep boxes PDK-independent: no layer names, grids or rules of a particular technology.
