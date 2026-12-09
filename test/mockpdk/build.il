;==================================================================
; build.il - Build the fake PDK library "mockPDK" (run by mockpdk.sh)
;
; Compiles $MOCKPDK_TF, a patched copy of the sample techfile shipped
; with Virtuoso (tools/dfII/samples/techfile/sample2007.tf: METAL1-8,
; VIA1-8, POLY, CONT, wells, standard vias, constraint group
; virtuosoDefaultSetup; mockpdk.sh makes the copy), into a new OA library
; at $MOCKPDK_DIR.
;==================================================================
let((dir src lib tf)
  dir = getShellEnvVar("MOCKPDK_DIR")
  src = getShellEnvVar("MOCKPDK_TF")
  unless(dir error("build.il: MOCKPDK_DIR not set"))
  unless(src && isFile(src) error("build.il: techfile not found: %L (MOCKPDK_TF)" src))
  lib = ddCreateLib("mockPDK" dir)
  unless(lib error("build.il: cannot create library mockPDK in %s" dir))
  tf = techOpenTechFile("mockPDK" "tech.db" "w")
  unless(tf error("build.il: cannot open techfile of mockPDK"))
  unless(tcLoadTechFile(tf src "w") error("build.il: tcLoadTechFile failed on %s" src))
  unless(techSaveTechFile(tf) error("build.il: techSaveTechFile failed"))
  printf("build.il: mockPDK built in %s from %s (%d layers)\n"
         dir src length(tf~>layers))
)
