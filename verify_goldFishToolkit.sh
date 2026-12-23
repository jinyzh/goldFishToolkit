#!/usr/bin/env bash
# Run alongside goldFishToolkit.il. Set DBACCESS to override the executable.
set -euo pipefail
base=$(cd -- "$(dirname -- "$0")" && pwd)
scratch=$(mktemp -d /tmp/goldFishToolkit.XXXXXXXX)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
mkdir gfTest
echo "DEFINE gfTest ./gfTest" > cds.lib
cp "$base/goldFishToolkit.il" .
cp "$base/gfParasitics.py" "$base/LayerStack_example.csv" .
cat > test.pex.netlist <<'DSPF'
*|DSPF 1.5
.SUBCKT TEST IN OUT
*|GROUND_NET 0
*|NET OUT 3f
*|P (OUT O 0.0 1 1)
*|S (OUT:1 2 3)
*|S (OUT:2 4 5)
R1 OUT OUT:1 5
R2 OUT:1 OUT:2 1.2k
C1 OUT 0 1e-15
CC1 OUT:2 IN:1 2f
*|NET IN 2f
*|S (IN:1 1 1)
* Instance Section
Rdev OUT IN 10k
.ENDS
DSPF
tail -n +2 test.pex.netlist >bad.dspf
head -n -1 test.pex.netlist >short.dspf
cat test.pex.netlist test.pex.netlist >multi.dspf
cp LayerStack_example.csv dup.csv
tail -1 LayerStack_example.csv >>dup.csv
cat > peers.dspf <<'DSPF'
*|DSPF 1.5
.subckt PEERS A B C D
*|NET A 5f
*|S (A:1 -1.5 3)
*|S (A:2 1 3)
r1 A:1 A:2 0.5
c0 A 0 1f
cc1 A:1 B 1f
cc2 A:2 C 1.5f
cc3 B A:2 1f
cc4 A D 0.5f
*|NET B 2f
*|NET C 1.5f
*|NET D 0.5f
.ends
DSPF
cat > check.il <<'END_SKILL'
load("./goldFishToolkit.il")
gfPass=0
procedure(gfCheck(label result)
  unless(result error("FAILED %s\n" label))
  gfPass=gfPass+1
  printf("PASS %s\n" label)
)
procedure(gfTestView(name)
  dbOpenCellViewByType("gfTest" name "layout" "maskLayout" "w")
)
procedure(gfBoxDBU(box)
  foreach(mapcar pt box list(round(1000*xCoord(pt)) round(1000*yCoord(pt))))
)
printf("Testing %s\n" getVersion())
top=gfTestView("top")
mid=gfTestView("mid")
leaf=gfTestView("leaf")
lpp=list("wire" "pin")
r=dbCreateRect(leaf lpp list(0:0 1:2))
p=dbCreatePolygon(leaf lpp list(0:0 1:0 0:1))
w=dbCreatePath(leaf lpp list(1:0 2:0) 0.2 "extendExtend")
s=dbCreatePathSeg(leaf lpp 0:1 0:2 0.2 "variable" "variable" list(0.1 0.3))
dbCreateProp(s "testProp" "string" "leave at source")
lbl=dbCreateLabel(leaf lpp 0:1 "Label" "centerCenter" "R0" "roman" 0.1)
lbl~>parent=s
foreach((fig label) list(r p w s) '("R" "P" "W" "S")
  dbCreatePin(dbMakeNet(leaf label) fig)
)
small=dbCreateInst(mid leaf "X" 3:4 "MX")
i1=dbCreateInst(top mid "I1" 10:20 "R90")
i2=dbCreateInst(top mid "I10" 0:0 "R0")
gfCheck("two-level refill" gfRefillAllPins(top)==8)
gfCheck("placement statistics" gfRefillStatInstScanned==4 && gfRefillStatInstCopied==2)
gfCheck("no copied labels or connectivity" length(top~>shapes)==8 && !top~>nets && !top~>terminals)
foreach(fig top~>shapes
  src=car(setof(srcFig leaf~>shapes srcFig~>pin && srcFig~>pin~>term~>name == fig~>goldFish_refill_term))
  xf=if(fig~>goldFish_refill_root=="I1" then i1~>transform else i2~>transform)
  when(fig~>objType=="polygon"
    expected=foreach(mapcar pt src~>points dbTransformPoint(dbTransformPoint(pt small~>transform) xf))
    gfCheck(strcat("polygon vertices " fig~>goldFish_refill_hierPath)
      length(fig~>points)==length(expected) && forall(pt expected member(pt fig~>points)))
  )
  gfCheck(strcat("transformed " fig~>goldFish_refill_hierPath " " fig~>objType)
    equal(gfBoxDBU(fig~>bBox) gfBoxDBU(dbTransformBBox(dbTransformBBox(src~>bBox small~>transform) xf))) &&
    fig~>purpose=="drawing" && !fig~>testProp && gfRefillFigP(fig))
)
gfCheck("source label and property intact" s~>children && s~>testProp)
gfCheck("repeat without duplicates" gfRefillAllPins(top)==8 && length(top~>shapes)==8)
old=top~>shapes
gfCheck("empty selection" gfRefillSelectedPins(top nil)==0 && equal(old top~>shapes))
gfCheck("non-instance selection" gfRefillSelectedPins(top old)==0 && equal(old top~>shapes))
gfPinRefillLibFilter='("unmatched")
gfCheck("library filter" gfRefillAllPins(top)==0 && equal(old top~>shapes))
gfPinRefillLibFilter=nil
gfPinRefillLayerFilter='("other")
gfCheck("layer filter" gfRefillAllPins(top)==0 && equal(old top~>shapes))
gfPinRefillLayerFilter=nil
keep=setof(fig old fig~>goldFish_refill_root=="I10")
gfCheck("I1 replacement keeps I10" gfRefillSelectedPins(top list(i1))==4 &&
  length(top~>shapes)==8 && forall(fig keep member(fig top~>shapes)))
gfAutoDeleteOldRefill=nil
gfCheck("additive mode" gfRefillSelectedPins(top list(i1))==4 && length(top~>shapes)==12)
gfAutoDeleteOldRefill=t
direct=dbCreateInst(top leaf "direct" 0:0 "R0")
old=top~>shapes
gfMaxHierDepth=0
gfCheck("depth error rolls back new shapes" !errset(gfRefillSelectedPins(top list(direct i1)) nil) && equal(old top~>shapes))
gfMaxHierDepth=64
other=dbCreateRect(top lpp list(5:5 6:6))
dbCreateProp(other gfPinRefillPropName "string" "t")
legacy=dbCreateRect(top lpp list(5:5 6:6))
dbCreateProp(legacy gfPinRefillPropName "string" "t")
dbCreateProp(legacy "goldFish_refill_srcCell" "string" "leaf")
dbCreateProp(legacy "goldFish_refill_hierPath" "string" "I1/X")
gfCheck("legacy cleanup and unrelated tag protection" gfDeleteRefillPins(top)==13 && equal(top~>shapes list(other)))
arr=gfTestView("array")
tile=gfTestView("tile")
dbCreatePin(dbMakeNet(tile "D") dbCreateRect(tile lpp list(0:0 1:2)))
foreach(orient '("R0" "R90" "R180" "R270" "MX" "MY" "MXR90" "MYR90")
  m=dbCreateSimpleMosaic(arr tile "A" 10:20 orient 2 3 4 5)
  gfCheck(strcat("2x3 array " orient) gfRefillAllPins(arr)==6 && equal(arr~>bBox m~>bBox) &&
    forall(f arr~>shapes length(setof(h arr~>shapes h~>goldFish_refill_hierPath==f~>goldFish_refill_hierPath || equal(h~>bBox f~>bBox)))==1))
  expect=m~>bBox
  dbDeleteObject(m)
  gfCheck(strcat("array extents " orient) equal(expect arr~>bBox))
  gfDeleteRefillPins(arr)
)
g=gfTestView("grid")
gi=dbCreateInst(g tile "GI" -0.004:0.008 "R90")
gr=dbCreateRect(g lpp list(-0.001:0.003 1.001:2.002))
gfCheck("instance and rect off grid" gfObjectOffGridP(gi 0.005) && gfObjectOffGridP(gr 0.005))
gfCheck("move and skip foreign view" gfSnapSelectedToGrid(g 0.005 list(gi gr r))==2)
gfCheck("snap at instance xy" equal(gi~>xy list(-0.005 0.01)))
gfCheck("snap translates entire rect" equal(gr~>bBox list(0.0:0.005 1.002:2.004)))
gfCheck("repeat snap" gfSnapSelectedToGrid(g 0.005 list(gi gr))==0)
gfCheck("invalid grids" !errset(gfSnapOneObjToGrid(gr g 0) nil) && !errset(gfSnapOneObjToGrid(gr g 0.0005) nil))
gfCheck("integer rounding" gfRoundToGrid(3 2)==4)
st=dbCreateSteiner(g list(1:1 2:2))
gfCheck("steiner deletion" gfClearFlightLinesBBoxFix(g)==1 && !g~>steiners && length(g~>shapes)==1)
dbSave(tile)
dbSave(g)
dbClose(g)
g=dbOpenCellViewByType("gfTest" "grid" "layout" "maskLayout" "r")
gfCheck("read-only protection" !errset(gfDeleteRefillPins(g) nil))
gfPinRefillPropName="gfTestCustomTag"
gfCheck("custom tag and delete" gfRefillSelectedPins(top list(direct))==4 &&
  gfDeleteRefillPins(top)==4 && equal(top~>shapes list(other)))
; Grid and octilinear geometry. Ordinary OA figures, no project libraries.
ga=gfTestView("angles")
lp=list("wire" "drawing")
gfCheck("all eight directions" forall(pt list(3:0 3:3 0:3 -3:3 -3:0 -3:-3 0:-3 3:-3) gfEdge45P(0:0 pt)))
gfCheck("reject degenerate / one DBU error" !gfEdge45P(0:0 0:0) && !gfEdge45P(0:0 999999:1000000))
gfCheck("no false closing line on open path" !gfContourIssues(list(0:0 2:0 2:1) nil 'center 1000 0.005 0 t))
gfCheck("explicit repeat of first point" !gfContourIssues(list(0:0 2:0 2:1 0:1 0:0) t 'polygon 1000 0.005 0 t))
poly=dbCreatePolygon(ga lp list(0:0 1:0 1:1 0.005:1))
issues=gfGeometryIssues(poly)
gfCheck("closing edge despite on-grid vertices" length(issues)==1 && caar(issues)=='angle && caddar(issues)==4 && !gfObjectOffGridP(poly 0.005))
gfCheck("selection-only checks do not edit" equal(poly~>points list(0.0:0.0 1.0:0.0 1.0:1.0 0.005:1.0)))
gfCheck("rigid snap refuses non-45" !gfSnapOneObjToGrid(poly ga 0.005))
gfCheck("closing edge corrected" gfFixSelectedGrid45(ga 0.005 list(poly))==1 && !gfGeometryIssues(poly))
gfCheck("repeat is stable" gfFixSelectedGrid45(ga 0.005 list(poly))==0)
poly=dbCreatePolygon(ga lp list(-2:0 -1:0 -1:1.001 -2:1))
gfCheck("interior vertex off grid" gfObjectOffGridP(poly 0.005) && gfPointOnGridP(car(poly~>bBox) 0.005))
gfCheck("negative coordinates corrected" gfFixSelectedGrid45(ga 0.005 list(poly))==1 && !gfGeometryIssues(poly))
far=dbCreatePolygon(ga lp list(0:0 1:0 1:1 0.3:1))
old=far~>points
gfCheck("large deviations untouched" gfFixSelectedGrid45(ga 0.005 list(far))==0 && equal(old far~>points))
line=dbCreatePath(ga lp list(0:0 1:0.001 1:1) 0.2 "extendExtend")
issues=gfGeometryIssues(line)
gfCheck("center and boundary violations" exists(issue issues cadr(issue)=='center && car(issue)=='angle) && exists(issue issues cadr(issue)=='outline && car(issue)=='angle))
gfCheck("path correction preserves style and width" gfFixSelectedGrid45(ga 0.005 list(line))==1 && line~>width==0.2 && line~>pathStyle=="extendExtend" && !gfGeometryIssues(line))
diag=dbCreatePath(ga lp list(0:0 1:1.005) 0.2 "extendExtend")
gfCheck("diagonal angle corrected" gfFixSelectedGrid45(ga 0.005 list(diag))==1 && !gfGeometryIssues(diag nil))
gfCheck("diagonal physical edge grid still reported" gfObjectOffGridP(diag 0.005) && forall(issue gfGeometryIssues(diag) cadr(issue)=='outline))
gfCheck("diagonal clean at one DBU" !gfGeometryIssues(diag 0.001))
rounded=dbCreatePath(ga lp list(0:0 1:1.005) 0.2 "roundRound")
old=rounded~>points
gfCheck("non-45 rounded end rollback" gfFixSelectedGrid45(ga 0.005 list(rounded))==0 && equal(old rounded~>points) && gfGeometryIssues(rounded nil))
seg=dbCreatePathSeg(ga lp 0:0 1:0 0.202 "truncate" "truncate")
gfCheck("pathSeg physical outline" gfObjectOffGridP(seg 0.005) && !gfGeometryIssues(seg nil))
gfCheck("pathSeg no reshape" gfFixSelectedGrid45(ga 0.005 list(seg))==0)
shift=dbCreatePolygon(ga lp list(0.001:0.002 1.001:0.002 1.001:1.002 0.001:1.002))
gfCheck("rigid whole polygon snap" gfSnapSelectedToGrid(ga 0.005 list(shift))==1 && !gfGeometryIssues(shift))
prot=dbCreatePolygon(ga lp list(0:0 1:0 1:1 0.005:1))
dbCreatePin(dbMakeNet(ga "A") prot)
gfCheck("pin protection" gfFixSelectedGrid45(ga 0.005 list(prot))==0 && gfGeometryIssues(prot))
gfCheck("reject crossed contour" !gfSimpleChain(list(0:0 1:1 1:0 0:1) t))
gfCheck("reject backtrack" !gfSimpleChain(list(0:0 2:0 1:0) nil))
gfCheck("no grid collapse" !gfSolve45(list(0:0 1:0 2:0 3:0 4:0) 5 nil))
gfCheck("foreign view skipped" gfFixSelectedGrid45(ga 0.005 list(r))==0)
gfCheck("rect upper right off-grid" gfObjectOffGridP(dbCreateRect(ga lp list(0:0 1.001:1)) 0.005))
foreach(orient '("R0" "R90" "R180" "R270" "MX" "MY" "MXR90" "MYR90")
  tr=list(-1.5:-1.5 orient 1.0)
  a=dbCreatePolygon(ga lp dbTransformPointList(list(0:0 1:0 1:0.501 0.5:1 0:1) tr))
  b=dbCreatePath(ga lp dbTransformPointList(list(0:0 1:0.001 1:1) tr) 0.2 "extendExtend")
  gfCheck(strcat("grid+45 transformed pair " orient)
    gfFixSelectedGrid45(ga 0.005 list(a b))==2 && !gfGeometryIssues(a) && !gfGeometryIssues(b))
)
gfCheck("0.010 custom grid" gfFixSelectedGrid45(ga 0.01 list(dbCreatePolygon(ga lp list(0:0 1:0 1:1 0.01:1))))==1)
gfCheck("reject invalid repair grid" !errset(gfFixSelectedGrid45(ga 0.0005 list(a)) nil))
gfCheck("read only vertex protection" !errset(gfFixSelectedGrid45(g 0.005 nil) nil))
gfCheck("four generic CSV layers" gfLoadLayerStack("LayerStack_example.csv")==4)
values=gfTraceRC("M1" 100 2)
gfCheck("sheet R and layer alias" equal(values gfTraceRC("Route1" 100 2)) && abs(car(values)-4.0)<1e-9)
gfCheck("reference capacitance" abs(cadr(values)-7.08335025)<1e-6)
gfCheck("straight partial L" abs(caddr(values)-97.75228)<1e-4 && !caddr(gfTraceRC("M1" 100 2 nil)))
gfCheck("area and fringe coefficients" abs(cadr(gfTraceRC("Top" 100 2))-4.8)<1e-9)
gfCheck("unmapped and missing values" !gfTraceRC("unknown" 100 2) && !car(gfTraceRC("Plane" 100 2)))
gfCheck("duplicate layer alias refused" !errset(gfLoadLayerStack("dup.csv") nil) && !gfStack)
gfCheck("rect trace geometry" equal(gfTraceSize(dbCreateRect(ga lp list(0:0 2:100))) list(100.0 2.0 t)))
gfCheck("path trace length" abs(car(gfTraceSize(line))-2)<1e-9)
gfCheck("pathSeg trace length" abs(car(gfTraceSize(seg))-1)<1e-9)
gfCheck("flat DSPF input" gfLoadDSPF("test.pex.netlist")==2 && gfPexDesign=="TEST")
row=car(gfPexRows)
gfCheck("ground coupling and total C" cadr(row)=="OUT" && atof(caddr(row))==3.0 && atof(nth(3 row))==1.0 && atof(nth(4 row))==2.0)
gfCheck("coupling attributed once per net" atof(nth(4 cadr(gfPexRows)))==2.0 && nth(7 row)=="IN")
gfCheck("peak segment only and both endpoints" atof(nth(5 row))==1200 && nth(6 row)=="2" && atof(nth(9 row))==2 && atof(nth(11 row))==4)
gfCheck("reject headerless pseudo-DSPF" !errset(gfLoadDSPF("bad.dspf") nil) && !gfPexRows)
gfCheck("reject truncated DSPF" !errset(gfLoadDSPF("short.dspf") nil))
gfCheck("reject duplicate subckt" !errset(gfLoadDSPF("multi.dspf") nil))
gfPexMap='(("OUT" "Z" "Z!"))
gfCheck("per-view alias map" gfPexName("OUT" "maskLayout")=="Z" && gfPexName("OUT" "schematic")=="Z!")
gfLoadDSPF("test.pex.netlist")
gfCheck("probe index and source point" gfProbeRows["OUT"] && equal(gfProbePoints["OUT"] list(4.0:5.0 2.0:3.0)))
gfCheck("reverse name mapping" equal(gfProbeResolve("Z!") list("OUT")) && !gfProbeResolve("OUT"))
gfCheck("reset map across designs" gfLoadDSPF("peers.dspf")==4 && !gfPexMap && !gfProbeRows["OUT"])
gfCheck("grouped coupling order" equal(gfProbePairs["A"] list(list("B" "2" "2") list("C" "1.5" "1") list("D" "0.5" "1"))))
gfCheck("reverse coupling" equal(gfProbePairs["B"] list(list("A" "2" "2"))))
gfCheck("top N, percent of coupling only" equal(gfProbePeers("A" 1) list(list("1" "B" "2" "50.00%" "2"))))
gfCheck("coordinate clipping" gfProbeInside(-1:3 list(-1:0 10:5)) && !gfProbeInside(-2:3 list(-1:0 10:5)))
gfPexMap='(("A" "LA" "shared") ("B" "LB" "shared"))
gfCheck("ambiguous mapping detected" length(gfProbeResolve("shared"))==2)
gfPexMap=nil
probeCV=dbOpenCellViewByType("gfTest" "PEERS" "schematic" "schematic" "w")
probe1=dbCreateLine(probeCV list("wire" "drawing") list(0:0 1:0))
probe2=dbCreateLine(probeCV list("wire" "drawing") list(1:0 2:0))
probe3=dbCreateLine(probeCV list("wire" "drawing") list(0:1 1:1))
probeNet=dbMakeNet(probeCV "A")
dbAddFigToNet(probe1 probeNet)
dbAddFigToNet(probe2 probeNet)
dbAddFigToNet(probe3 dbMakeNet(probeCV "B"))
gfCheck("same-net multiselect" equal(gfProbeNetNames(list(probe1 probe2 probeNet)) list("A")))
gfCheck("multiple nets detected" length(gfProbeNetNames(list(probe1 probe3)))==2)
gfCheck("empty selection" !gfProbeNetNames(nil))
gfPexMap='(("A" "LA" "schA") ("B" "LB" "schB"))
gfCheck("layout alias to DSPF" equal(gfProbeResolve("LA" "maskLayout") list("A")))
gfCheck("ignore mapped-away layout name" !gfProbeResolve("A" "maskLayout"))
gfCheck("layout alias is view specific" !gfProbeResolve("schA" "maskLayout"))
gfPexMap='(("A" "LB" "schA") ("B" "LB" "schB"))
gfCheck("ambiguous layout alias" length(gfProbeResolve("LB" "maskLayout"))==2)
gfPexMap='(("A" "B" "schA"))
gfCheck("layout alias collides with direct name" length(gfProbeResolve("B" "maskLayout"))==2)
gfPexMap=nil
gfCheck("latest layout" gfProbeChanged(1 2 1 3 "schematic")=="maskLayout")
gfCheck("latest schematic" gfProbeChanged(1 2 3 2 "maskLayout")=="schematic")
gfCheck("unchanged selections" !gfProbeChanged(1 2 1 2 "schematic"))
gfCheck("no takeover on clear" !gfProbeChanged(1 2 1 nil "schematic"))
gfCheck("simultaneous changes" gfProbeChanged(1 2 3 4 "maskLayout")=="maskLayout")
gfCheck("switch and clear" gfProbeChanged(1 2 nil 3 "schematic")=="maskLayout")
gn=dbMakeNet(ga "probeLayout")
gr=dbCreateRect(ga lp list(1:2 3:4))
gp=dbCreatePolygon(ga lp list(1:2 2:2 2:3))
gw=dbCreatePath(ga lp list(1:2 2:2) 0.2)
gs=dbCreatePathSeg(ga lp 1:2 2:2 0.2 "truncate" "truncate")
foreach(fig list(gr gp gw gs)
 dbAddFigToNet(fig gn)
 gfCheck(strcat("connected layout " fig~>objType) equal(gfProbeNetNames(list(fig)) list("probeLayout"))))
gfCheck("connected layout group" equal(gfProbeNetNames(list(gw gr gp gs gn)) list("probeLayout")))
gfCheck("no OA connection" !gfProbeNetNames(list(dbCreateRect(ga lp list(5:2 6:3)))))
gfCheck("failed import clears index" !errset(gfLoadDSPF("bad.dspf") nil) && !gfProbeRows["A"] && !gfProbePairs["A"])
; Simulate a failed move only inside this disposable dbAccess process.
procedure(gfMoveFigByDelta(fig cv dx dy) nil)
bad=dbCreateRect(top lpp list(1.001:1.001 2:2))
gfCheck("failed move not counted" gfSnapSelectedToGrid(top 0.005 list(bad))==0 &&
  gfObjectOffGridP(bad 0.005))
printf("ALL PASS %d\n" gfPass)
exit()
END_SKILL
"${DBACCESS:-dbAccess}" -load check.il </dev/null 2>&1 | tee result.log
grep -qx 'ALL PASS 135' result.log
if grep -Fq '*Error*' result.log; then exit 1; fi
