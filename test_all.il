;==================================================================
; test_all.il - Headless test run for skillbox (steps 1-5)
;
; Run with vrun.sh (no .cdsinit / .cdsenv, no GUI):
;   vrun.sh -c /path/to/cds.lib -l test_all.log test_all.il
;
; vtest.sh passes a cds.lib defining the tech library below: the fake PDK
; mockPDK (test/bin/mockpdk.sh, from Virtuoso's sample2007.tf) unless
; test/site.conf names another. skillbox is loaded from the folder of
; this file. Without any, steps 4 and 5b run on a
; minimal in-memory tech library built on the fly.
;
; Steps:
;   1. Load skillbox and import all boxes
;   2. Unit tests of List, Math, Bbox
;   3. Leak check: box functions must not touch global variables
;   4. Layout box on a scratch cellview (in a temp library)
;   5. SnapGrid: mode bookkeeping + techfile functions
;
; Not covered (needs a real layout window): Sg->applyMode,
; Sg->setActive/setVisible, Layout->createViaAuto, Layout->flatten.
;
; NOTE: this is a plain SKILL (.il) file. Every variable here has the
; prefix "vrt" so it cannot mask a leak checked in step 3.
;==================================================================

;------------------------------------------------------------------
; CONFIG - adjust to your setup
;------------------------------------------------------------------
vrtSkillboxPath = substring(get_filename(piport) 1 strlen(get_filename(piport)) - strlen(rindex(get_filename(piport) "/")))  ; the folder of this file
vrtTechLib      = or(getShellEnvVar("VTEST_TECHLIB") "mockPDK")  ; vtest.sh: mockPDK unless site.conf says otherwise
vrtCutLpp       = list(or(getShellEnvVar("VTEST_CUTLAYER") "VIA1") "drawing")  ; any drawable LPP of the tech
vrtLayoutLib    = nil  ; nil: create a temp scratch lib. Or the name of an
                       ; existing writable lib attached to vrtTechLib.

;------------------------------------------------------------------
; Tiny test harness
;------------------------------------------------------------------
vrtPass = 0
vrtFail = 0
vrtSkip = 0

procedure(vrtReport(name ok)
  if(ok then
    vrtPass = vrtPass + 1
    printf("  PASS  %s\n" name)
  else
    vrtFail = vrtFail + 1
    printf("  FAIL  %s\n" name)
  )
  ok
)

; Check that expr evaluates without error to non-nil (errors are printed).
defmacro(vrtCheck (name expr)
  `vrtReport(,name let((vrtRes) vrtRes = errset(,expr t) vrtRes && car(vrtRes)))
)

; Check that expr raises an error.
defmacro(vrtCheckError (name expr)
  `vrtReport(,name !errset(,expr))
)

procedure(vrtSkipped(name why)
  vrtSkip = vrtSkip + 1
  printf("  SKIP  %s (%s)\n" name why)
)

procedure(vrtStep(title)
  printf("\n== %s\n" title)
)

procedure(vrtClose(a b)
  abs(a - b) < 1e-6
)

procedure(vrtBoxClose(b1 b2)
  vrtClose(xCoord(car(b1)) xCoord(car(b2))) && vrtClose(yCoord(car(b1)) yCoord(car(b2))) &&
  vrtClose(xCoord(cadr(b1)) xCoord(cadr(b2))) && vrtClose(yCoord(cadr(b1)) yCoord(cadr(b2)))
)

;==================================================================
vrtStep("1. Load skillbox")
;==================================================================
vrtSkillPath = getSkillPath()
vrtCheck("load skillbox.ils" load(strcat(vrtSkillboxPath "/skillbox.ils")))
vrtCheck("boxRoot is the folder of skillbox.ils" boxRoot == vrtSkillboxPath)
vrtCheck("loading skillbox leaves the SKILL path alone" getSkillPath() == vrtSkillPath)
foreach(vrtName list("List" "Math" "Bbox" "Layout" "SnapGrid" "Mpt")
  vrtCheck(sprintf(nil "boxImport(\"%s\")" vrtName) boxImport(vrtName))
)
vrtCheck("boxList() lists all 6 boxes" length(boxList(?print nil)) >= 6)

; Handles, as a user's .cdsinit would set them
Layout = boxGet("Layout")
Sg     = boxGet("SnapGrid")
Mpt    = boxGet("Mpt")
Bbox   = boxGet("Bbox")

;==================================================================
; 3a. Plant sentinels BEFORE running anything (checked at the end).
;     These are names that were assigned without let() before the fix.
;==================================================================
vrtSentinels = '(tf mode acc len idx cst grid shapes numX numY boxW pitchX
                 names layer purpose obj viaOpts rect metals ys diff
                 defName win sess cg g cycle rest next
                 masks todo counts problems entry cur cells open state saved ok)
foreach(vrtS vrtSentinels set(vrtS 'vrtSentinel))

;==================================================================
vrtStep("2. Unit tests (List, Math, Bbox)")
;==================================================================
foreach(vrtT list("List/test.ils" "Math/test.ils" "Bbox/test.ils")
  vrtCheck(vrtT load(strcat(vrtSkillboxPath "/" vrtT)))
)
; the test files reload the boxes; refresh the handles
Bbox = boxGet("Bbox")

;==================================================================
vrtStep("4. Layout box (scratch cellview)")
;==================================================================
vrtCv = nil
vrtLib = nil
vrtTf = nil

if(vrtLayoutLib then
  vrtLib = ddGetObj(vrtLayoutLib)
else
  when(ddGetObj(vrtTechLib)
    vrtLib = ddCreateLib("vrtScratch" "./vrtScratch")
    ; attach (reference) the PDK tech library; signature differs between
    ; versions, so try the common forms
    unless(errset(techBindTechFile(vrtLib vrtTechLib nil t))
      errset(techBindTechFile(vrtLib vrtTechLib))
    )
  )
)

when(vrtLib
  vrtTf = techGetTechFile(vrtLib)
  unless(vrtTf && techGetLayerNum(vrtTf car(vrtCutLpp))
    printf("  (tech library %s not attached to %s, or layer %s missing)\n"
           vrtTechLib vrtLib~>name car(vrtCutLpp))
    vrtTf = nil
  )
)

; No PDK: build a mock library with its own minimal techfile (one cut
; layer). Enough for the Layout and SnapGrid techfile tests; anything
; that needs real PDK vias or rules is not covered by this path.
vrtTechMode = if(vrtTf vrtTechLib "none")
unless(vrtTf
  printf("  (no PDK tech %s: building mock tech library vrtMock)\n" vrtTechLib)
  vrtLib = ddCreateLib("vrtMock" "./vrtMock")
  when(vrtLib
    vrtTf = car(errset(techOpenTechFile("vrtMock" "tech.db" "w") t))
    when(vrtTf
      when(fboundp('techSetDBUPerUU)
        errset(techSetDBUPerUU(vrtTf "maskLayout" 1000.0) t))
      errset(techCreateLayer(vrtTf 1 car(vrtCutLpp)) t)
      errset(techCreateLP(vrtTf vrtCutLpp car(vrtCutLpp)) t)
      unless(techGetLayerNum(vrtTf car(vrtCutLpp))
        printf("  (mock techfile has no layer %s)\n" car(vrtCutLpp))
        vrtTf = nil
      )
    )
  )
  when(vrtTf vrtTechMode = "mock")
)
printf("== tech used: %s (VTEST_TECHLIB=%L)\n" vrtTechMode getShellEnvVar("VTEST_TECHLIB"))

if(!vrtTf then
  vrtSkipped("Layout tests"
    sprintf(nil "no library with tech %s: pass a cds.lib defining it with -c, or set vrtLayoutLib" vrtTechLib))
else
  vrtCv = dbOpenCellViewByType(vrtLib~>name "vrt_test" "layout" "maskLayout" "w")
  vrtCheck("open scratch cellview" vrtCv)

  when(vrtCv
    ; createArray: 3 x 2 copies of a 0.1 x 0.1 rect, pitch 0.2 / 0.3
    vrtRect = dbCreateRect(vrtCv vrtCutLpp list(0:0 0.1:0.1))
    vrtArr = nil
    vrtCheck("createArray 3x2 returns 6 shapes"
      length(vrtArr = Layout->createArray(vrtCv vrtRect 3 2 0.2 0.3)) == 6)
    vrtCheck("createArray covers (0,0)-(0.5,0.4)"
      vrtBoxClose(Bbox->fromObjects(vrtArr) list(0:0 0.5:0.4)))
    vrtCheckError("createArray rejects numX = 0"
      Layout->createArray(vrtCv vrtRect 0 2 0.2 0.3))

    ; createViaArray: 2.05 x 2.05 box, 0.1 cuts, 0.1 space -> 10 x 10, centered
    vrtVias = nil
    vrtCheck("createViaArray fills 10x10 = 100 cuts"
      length(vrtVias = Layout->createViaArray(vrtCv vrtCutLpp list(10:0 12.05:2.05) 0.1 0.1 0.1 0.1)) == 100)
    vrtCheck("createViaArray is centered in the box"
      let((vrtC) vrtC = Bbox->center(Bbox->fromObjects(vrtVias))
        vrtClose(xCoord(vrtC) 11.025) && vrtClose(yCoord(vrtC) 1.025)))
    vrtCheck("createViaArray ?padX 0.3 -> 7 x 10 = 70 cuts"
      length(Layout->createViaArray(vrtCv vrtCutLpp list(20:0 22.05:2.05) 0.1 0.1 0.1 0.1 ?padX 0.3)) == 70)
    vrtCheck("createViaArray returns nil when nothing fits"
      !Layout->createViaArray(vrtCv vrtCutLpp list(30:0 30.05:0.05) 0.1 0.1 0.1 0.1))
    vrtCheckError("createViaArray rejects size 0"
      Layout->createViaArray(vrtCv vrtCutLpp list(40:0 42:2) 0 0.1 0.1 0.1))

    ; createPin: rect + label with the given text, label at the rect center
    vrtPin = nil
    vrtCheck("createPin returns (rect label)"
      length(vrtPin = Layout->createPin(vrtCv "A" vrtCutLpp list(50:0 51:1))) == 2)
    vrtCheck("createPin label text and position"
      cadr(vrtPin)~>theLabel == "A" &&
      vrtClose(xCoord(cadr(vrtPin)~>xy) 50.5) && vrtClose(yCoord(cadr(vrtPin)~>xy) 0.5))

    ; nudgeFigs: an unselected rect moves exactly, also by one DBU
    vrtNudge = dbCreateRect(vrtCv vrtCutLpp list(60:0 61:1))
    vrtCheck("nudgeFigs moves one figure"
      Layout->nudgeFigs(list(vrtNudge) list(0.25 -0.001)) == 1)
    vrtCheck("nudgeFigs distance is exact"
      vrtBoxClose(vrtNudge~>bBox list(60.25:-0.001 61.25:0.999)))
  )
)

; niceStep: whole number of units in a 1-2-5 series (pure math)
vrtCheck("niceStep rounds down to 1-2-5 units"
  vrtClose(Layout->niceStep(0.37 0.005) 0.25) && vrtClose(Layout->niceStep(12.0 0.001) 10.0)
  && vrtClose(Layout->niceStep(0.03 0.01) 0.02))
vrtCheck("niceStep is at least one unit"
  vrtClose(Layout->niceStep(0.0001 0.005) 0.005))

;==================================================================
vrtStep("5. SnapGrid")
;==================================================================
; 5a. Mode bookkeeping (pure data, no techfile or window needed)
vrtCheck("createMode" Sg->createMode("vrtMode" list("gA") nil ?replace t))
vrtCheckError("createMode refuses duplicate without ?replace"
  Sg->createMode("vrtMode" nil nil))
vrtCheck("listModes contains vrtMode" member("vrtMode" Sg->listModes()))
vrtCheck("addGridToMode" Sg->addGridToMode("vrtMode" "gB" ?visible t))
vrtCheck("addGridToMode: active = (gB gA), visible = (gB)"
  Sg->getMode("vrtMode")->active == list("gB" "gA") && Sg->getMode("vrtMode")->visible == list("gB"))
vrtCheck("addGridToMode twice does not duplicate"
  Sg->addGridToMode("vrtMode" "gB") && Sg->getMode("vrtMode")->active == list("gB" "gA"))
vrtCheckError("addGridToMode on unknown mode raises an error"
  Sg->addGridToMode("vrtNoSuchMode" "gX"))
vrtCheck("removeGridFromMode removes only that grid"
  Sg->removeGridFromMode("vrtMode" "gA") && Sg->getMode("vrtMode")->active == list("gB")
  && Sg->getMode("vrtMode")->visible == list("gB"))
vrtCheck("removeGridFromMode last grid -> empty mode"
  Sg->removeGridFromMode("vrtMode" "gB") && !Sg->getMode("vrtMode")->active
  && !Sg->getMode("vrtMode")->visible)
vrtCheckError("removeGridFromMode on unknown mode raises an error"
  Sg->removeGridFromMode("vrtNoSuchMode" "gX"))
Sg->deleteMode("vrtMode")
vrtCheck("deleteMode" !Sg->getMode("vrtMode"))

; 5b. Techfile functions (in-memory only; the techfile is never saved)
if(!vrtTf then
  vrtSkipped("SnapGrid techfile tests" "no tech library, see step 4")
else
  vrtCheck("listGrids returns a list" listp(Sg->listGrids(vrtTf)))
  vrtCheck("create a test grid"
    Sg->create(vrtTf "vrt_grid_h" list("vrtSgLayer" "vrtSgPurpose") "horizontal" 0.1
               list(list(car(vrtCutLpp) list(0.0)))))
  vrtCheck("get finds it" Sg->get(vrtTf "vrt_grid_h"))
  vrtCheck("listGrids ?dir \"horizontal\" contains it"
    member("vrt_grid_h" Sg->listGrids(vrtTf ?dir "horizontal")))
  vrtCheck("listGrids ?dir \"vertical\" does not"
    !member("vrt_grid_h" Sg->listGrids(vrtTf ?dir "vertical")))
  vrtCheck("delete removes it"
    Sg->delete(vrtTf "vrt_grid_h") && !Sg->get(vrtTf "vrt_grid_h"))
  vrtCheckError("create rejects a bad direction"
    Sg->create(vrtTf "vrt_grid_x" list("vrtSgLayer" "vrtSgPurpose") "diagonal" 0.1 nil))
)
; 5c. Cycle order (pure logic)
Sg->createMode("vrtM1" nil nil ?replace t)
Sg->createMode("vrtM2" nil nil ?replace t)
Sg->createMode("vrtM3" nil nil ?replace t)
Sg->setCycle(list("vrtM2" "vrtM3" "vrtM1"))
vrtCheck("nextMode follows setCycle"    Sg->nextMode("vrtM2") == "vrtM3")
vrtCheck("nextMode wraps around"        Sg->nextMode("vrtM1") == "vrtM2")
vrtCheck("nextMode nil -> first"        Sg->nextMode(nil) == "vrtM2")
vrtCheck("nextMode unknown -> first"    Sg->nextMode("vrtNope") == "vrtM2")
Sg->setCycle(list("vrtM2" "vrtGone" "vrtM1"))
vrtCheck("nextMode skips deleted modes" Sg->nextMode("vrtM2") == "vrtM1")
Sg->setCycle(nil)
vrtCheck("default cycle = listModes"    Sg->nextMode(nil) == car(Sg->listModes()))
foreach(vrtM '("vrtM1" "vrtM2" "vrtM3") Sg->deleteMode(vrtM))

; 5d. Default constraint resolver + setActive/isActive (no window: the
;     resolver creates the snapGrid constraints directly in the cellview)
if(!(vrtTf && vrtCv) then
  vrtSkipped("SnapGrid activation tests" "no tech library / cellview, see step 4")
else
  ; constraint functions may ask for the next layout license (modal);
  ; .cdsenv answers that in real sessions, vrun.sh skips .cdsenv
  envSetVal("license" "VSEL_UseNextLicense"  'string "always")
  envSetVal("license" "VLSXL_UseNextLicense" 'string "always")
  Sg->_cstResolver = nil
  vrtCheck("create grids vrt_gh, vrt_gh2, vrt_gv"
    Sg->create(vrtTf "vrt_gh"  list("vrtSgLayer" "vrtGh")  "horizontal" 0.1 list(list(car(vrtCutLpp) list(0.0)))) &&
    Sg->create(vrtTf "vrt_gh2" list("vrtSgLayer" "vrtGh2") "horizontal" 0.3 list(list(car(vrtCutLpp) list(0.0)))) &&
    Sg->create(vrtTf "vrt_gv"  list("vrtSgLayer" "vrtGv")  "vertical"   0.2 list(list(car(vrtCutLpp) list(0.0)))))
  vrtCheck("default resolver: horizontal constraint"
    Sg->defaultCstResolver(vrtCv "horizontal")~>defName == "snapGridHorizontal")
  vrtCheck("default resolver: vertical constraint"
    Sg->defaultCstResolver(vrtCv "vertical")~>defName == "snapGridVertical")
  vrtCheck("default resolver: same object on 2nd call"
    Sg->defaultCstResolver(vrtCv "vertical") == Sg->defaultCstResolver(vrtCv "vertical"))
  vrtCheck("setActive vrt_gh"           Sg->setActive(vrtCv "vrt_gh" t) && Sg->isActive(vrtCv "vrt_gh"))
  vrtCheck("setActive vrt_gh2"          Sg->setActive(vrtCv "vrt_gh2" t) && Sg->isActive(vrtCv "vrt_gh2"))
  vrtCheck("vertical untouched"         !Sg->isActive(vrtCv "vrt_gv"))
  vrtCheck("deactivate both -> \" \""   Sg->setActive(vrtCv "vrt_gh" nil) && Sg->setActive(vrtCv "vrt_gh2" nil) &&
                                         Sg->defaultCstResolver(vrtCv "horizontal")->value == list(" "))
  vrtCheck("currentMode nil before applyMode" !Sg->currentMode(vrtCv))
  foreach(vrtG '("vrt_gh" "vrt_gh2" "vrt_gv") Sg->delete(vrtTf vrtG))
)
vrtSkipped("setVisible / applyMode visibility" "need a layout window")

;==================================================================
vrtStep("6. Mpt (mock techfile with mask layers)")
;==================================================================
; Masks need a processNode, which only the ASCII techfile sets:
; MA 2 masks, MB 3 masks, MC 1 mask (not colorable).
vrtMptTf = nil
vrtMptPort = outfile("./vrtMpt.tf")
when(vrtMptPort
  fprintf(vrtMptPort "controls( processNode(0.007) )\nlayerDefinitions(\n techPurposes( )\n techLayers(\n  ( MA 10 MA 2 )\n  ( MB 11 MB 3 )\n  ( MC 12 MC )\n )\n techLayerPurposePriorities(\n  ( MA drawing ) ( MB drawing ) ( MC drawing )\n )\n)\n")
  close(vrtMptPort)
  when(ddCreateLib("vrtMpt" "./vrtMpt")
    vrtMptTf = car(errset(techOpenTechFile("vrtMpt" "tech.db" "w") t))
    when(vrtMptTf
      errset(techSetDBUPerUU(vrtMptTf "maskLayout" 1000.0) t)
      unless(car(errset(tcLoadTechFile(vrtMptTf "./vrtMpt.tf" "w") t)) vrtMptTf = nil))))

if(!vrtMptTf then
  vrtSkipped("Mpt tests" "could not build the mock MPT techfile")
else
  vrtMptSub = dbOpenCellViewByType("vrtMpt" "sub" "layout" "maskLayout" "w")
  vrtMptSubGray = dbCreateRect(vrtMptSub list("MA" "drawing") list(0:0 1:1))
  dbSave(vrtMptSub)
  vrtMptCv = dbOpenCellViewByType("vrtMpt" "top" "layout" "maskLayout" "w")
  vrtA  = dbCreateRect(vrtMptCv list("MA" "drawing") list(0:0 1:1))
  vrtB  = dbCreateRect(vrtMptCv list("MB" "drawing") list(2:0 3:1))
  vrtC  = dbCreateRect(vrtMptCv list("MC" "drawing") list(4:0 5:1))
  vrtLbl = dbCreateLabel(vrtMptCv list("MA" "drawing") 0:0 "x" "centerCenter" "R0" "stick" 0.1)
  dbCreateInst(vrtMptCv vrtMptSub nil 10:0 "R0")
  vrtR = nil

  vrtCheck("status lists MA(2) MB(3)"
    equal(Mpt->status(vrtMptCv) '(("MA" 2) ("MB" 3))))
  vrtCheck("layers: colorable layers, quiet" equal(Mpt->layers(vrtMptCv) '(("MA" 2) ("MB" 3))))
  vrtCheck("layers: nil without a cellView" !Mpt->layers(nil))
  vrtCheck("numMasks: MA 2, MB 3, MC nil"
    Mpt->numMasks(vrtA) == 2 && Mpt->numMasks(vrtB) == 3 && !Mpt->numMasks(vrtC))
  vrtCheck("new shapes are gray (color 0)" Mpt->color(vrtA) == 0)

  vrtR = Mpt->setColor(list(vrtA vrtB vrtC vrtLbl) 1)
  vrtCheck("setColor 1: MA and MB done, MC and label skipped"
    vrtR->done == 2 &&
    equal(vrtR->skipped '(("layer has one mask" 1) ("not a colorable shape" 1))))
  vrtCheck("setColor 1: mask1 and locked"
    Mpt->color(vrtA) == 1 && dbIsShapeColorLocked(vrtA) && dbIsShapeColorLocked(vrtB))
  vrtR = Mpt->setColor(list(vrtA vrtB) 3)
  vrtCheck("setColor 3: only on the 3-mask layer, over a lock"
    vrtR->done == 1 && Mpt->color(vrtB) == 3 && Mpt->color(vrtA) == 1 &&
    equal(vrtR->skipped '(("layer has 2 masks" 1))))
  vrtCheckError("setColor rejects n = 0" Mpt->setColor(list(vrtA) 0))

  Mpt->cycle(list(vrtA vrtB))
  vrtCheck("cycle: MA 1 -> 2, MB 3 -> 1, still locked"
    Mpt->color(vrtA) == 2 && Mpt->color(vrtB) == 1 && dbIsShapeColorLocked(vrtA))
  Mpt->cycle(list(vrtA))
  vrtCheck("cycle: MA 2 -> 1 (2 masks)" Mpt->color(vrtA) == 1)

  vrtR = Mpt->unlock(list(vrtA vrtA))
  vrtCheck("unlock, second time: not locked"
    !dbIsShapeColorLocked(vrtA) && vrtR->done == 1 && equal(vrtR->skipped '(("not locked" 1))))
  vrtCheck("lock again" Mpt->lock(list(vrtA))->done == 1 && dbIsShapeColorLocked(vrtA))
  vrtCheck("lock skips gray shapes"
    equal(Mpt->lock(list(vrtMptSubGray))->skipped '(("uncolored" 1))))

  vrtCheck("unlockAll / lockAll"
    Mpt->unlockAll(vrtMptCv)->done == 2 && !dbIsShapeColorLocked(vrtB) &&
    Mpt->lockAll(vrtMptCv)->done == 2 && dbIsShapeColorLocked(vrtB))

  Mpt->configure(?layers '("MB"))
  vrtCheck("configure ?layers: other layers skipped"
    equal(Mpt->setColor(list(vrtA) 2)->skipped '(("layer not in Mpt layers" 1))) && Mpt->color(vrtA) == 1)
  Mpt->configure(?layers nil)

  vrtCheck("check: gray shape in the sub cell"
    equal(Mpt->check(vrtMptCv ?print nil) '(("vrtMpt/sub/layout" "MA" 1 0 nil))))
  vrtCheck("check ?hier nil: top is clean" !Mpt->check(vrtMptCv ?hier nil ?print nil))
  Mpt->unlock(list(vrtA))
  vrtCheck("check: unlocked shape in top"
    member('("vrtMpt/top/layout" "MA" 0 1 nil) Mpt->check(vrtMptCv ?print nil)))
  Mpt->setColor(list(vrtA vrtMptSubGray) 2)
  vrtCheck("check: all colored and locked" !Mpt->check(vrtMptCv ?print nil))
  vrtCheck("report returns the result" Mpt->report("test" vrtR) == vrtR)
  ; engine off here: recolor must leave colors as they are, locked again
  vrtR = Mpt->recolor(list(vrtA vrtB vrtC))
  vrtCheck("recolor with the engine off keeps colors, locked"
    vrtR->done == 2 && Mpt->color(vrtA) == 2 && dbIsShapeColorLocked(vrtA) && dbIsShapeColorLocked(vrtB))
  Mpt->method("connectedShapes")
  vrtR = Mpt->recolor(list(vrtA) ?method "colorSpacing")
  vrtCheck("recolor ?method: colors kept, engine method restored"
    vrtR->done == 1 && Mpt->color(vrtA) == 2 && Mpt->method() == "connectedShapes")
  vrtCheckError("recolor rejects an unknown method" Mpt->recolor(list(vrtA) ?method "byMagic"))
  ; toggleLock: any unlocked -> lock all, else unlock all
  Mpt->unlock(list(vrtA))
  vrtR = Mpt->toggleLock(list(vrtA vrtB vrtC))
  vrtCheck("toggleLock with one unlocked shape locks"
    vrtR->action == "locked" && vrtR->done == 1 && dbIsShapeColorLocked(vrtA) && dbIsShapeColorLocked(vrtB))
  vrtR = Mpt->toggleLock(list(vrtA vrtB vrtC))
  vrtCheck("toggleLock with all locked unlocks"
    vrtR->action == "unlocked" && vrtR->done == 2 && !dbIsShapeColorLocked(vrtA) && !dbIsShapeColorLocked(vrtB))
  ; lock mode off: results stay unlocked, check ignores unlocked shapes
  Mpt->configure(?lock nil)
  Mpt->setColor(list(vrtA) 1)
  Mpt->cycle(list(vrtB))
  vrtCheck("lock mode off: setColor/cycle leave shapes unlocked"
    Mpt->color(vrtA) == 1 && !dbIsShapeColorLocked(vrtA) && !dbIsShapeColorLocked(vrtB))
  vrtCheck("lock mode off: check accepts unlocked shapes" !Mpt->check(vrtMptCv ?print nil))
  Mpt->configure(?lock t)
  vrtCheck("lock mode on: check reports them again" length(Mpt->check(vrtMptCv ?print nil)) == 2)
  Mpt->lockAll(vrtMptCv)
  vrtCheckError("configure rejects layers that are not strings" Mpt->configure(?layers '(1 2)))
  ; engine settings: get/set wrappers on the mpt env vars
  vrtV = Mpt->engine()
  vrtCheck("engine: set and get"
    Mpt->engine(t) == t && envGetVal("mpt" "coloringEngineEnabled") && Mpt->engine(nil) == nil && !Mpt->engine())
  Mpt->engine(vrtV)
  envSetVal("mpt" "propagateLocksToConnectedShapes" 'boolean nil)
  vrtCheck("autoLock: on also sets propagateLocksToConnectedShapes"
    Mpt->autoLock(t) && envGetVal("mpt" "autoPropagateLock") && envGetVal("mpt" "propagateLocksToConnectedShapes"))
  vrtCheck("autoLock: off clears only autoPropagateLock"
    !Mpt->autoLock(nil) && !Mpt->autoLock() && envGetVal("mpt" "propagateLocksToConnectedShapes"))
  envSetVal("mpt" "propagateLocksToConnectedShapes" 'boolean nil)
  vrtCheck("method: set and get"
    Mpt->method("colorSpacing") == "colorSpacing" && Mpt->method() == "colorSpacing" &&
    Mpt->method("connectedShapes") == "connectedShapes")
  vrtCheckError("method rejects an unknown method" Mpt->method("byMagic"))
  vrtCheck("showColors: set and get"
    !Mpt->showColors(nil) && !envGetVal("mpt" "displayMaskColor") && Mpt->showColors(t) && Mpt->showColors())
)

;==================================================================
vrtStep("3. Leak check (globals planted before steps 2, 4, 5, 6)")
;==================================================================
foreach(vrtS vrtSentinels
  vrtReport(sprintf(nil "global '%s' untouched" vrtS)
    boundp(vrtS) && symeval(vrtS) == 'vrtSentinel)
)

;------------------------------------------------------------------
; Cleanup + summary
;------------------------------------------------------------------
when(vrtCv dbPurge(vrtCv))
when(vrtLayoutLib && vrtLib
  let((vrtCell) vrtCell = ddGetObj(vrtLayoutLib "vrt_test")
    when(vrtCell ddDeleteObj(vrtCell))))

printf("\n== Summary: %d passed, %d failed, %d skipped\n" vrtPass vrtFail vrtSkip)
when(vrtFail > 0
  error("%d check(s) failed" vrtFail)
)
