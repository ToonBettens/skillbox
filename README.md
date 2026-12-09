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
any global names, and `test_all.il` checks that no box function leaks one.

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

```bash
test/bin/vtest.sh                  # all boxes, headless: PASS/FAIL/SKIP summary
test/bin/vtest.sh path/to/x.il     # another test script
test/bin/vrun.sh -k -l x.log x.il  # any SKILL script in a clean headless Virtuoso, exit 0/1
```

`virtuoso` must be in `PATH` (or put the `export` lines that set it up in a plain-bash
`.envrc` in the repo root; it is not tracked).

`test_all.il` loads every box, runs the unit tests (`<Box>/test.ils`), checks that no box
function leaks a global variable, and exercises Layout, SnapGrid and Mpt on a scratch
library. `vrun.sh` runs without any `.cdsinit` or `.cdsenv`, in an empty temporary folder,
so your own setup never affects a result.

No PDK needed: the tech library is **mockPDK**, built once into `test/run/` by
`test/bin/mockpdk.sh` from a copy of Virtuoso's sample techfile (`sample2007.tf`), with all
layers drawable, a 0.0005 manufacturing grid and two or three masks on METAL1/METAL2. To test
on a real PDK, copy `test/site.conf.example` to `test/site.conf` and set `CDSLIB` and
`VTEST_TECHLIB`.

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
  undeclared variable set inside a lambda becomes a global. `test_all.il` catches such leaks
  (step 3): add the names of new local variables to its sentinel list.
- Give every function a doc header (purpose, arguments with types, return value).
- Unit tests go in `<Name>/test.ils`; add the box to `test_all.il`.
- Keep boxes PDK-independent: no layer names, grids or rules of a particular technology.
