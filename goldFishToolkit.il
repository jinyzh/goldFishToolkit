/***********************************************************************
 * goldFishToolkit.il
 *
 * Schematic and layout utilities for Cadence Virtuoso.
 * Net Inspector follows layout and schematic selections and compares coupled nets.
 * Keep gfParasitics.py beside this file for flat DSPF and CSV imports.
 *
 * Features:
 *   1. Hierarchical Pin Refill
 *      - Traverse instances and simple mosaics (top instances at depth 0).
 *      - Copy each instance master's terminal pin geometries to the
 *        current top layout as drawing shapes.
 *      - Each generated shape is tagged by property, so it can be
 *        deleted safely later.
 *
 *   2. Snap Selected (Translate Only)
 *      - Check grid and 45-degree edges of polygons and path outlines.
 *      - Keep translation separate from optional vertex repair.
 *      - Repair unconnected simple polygons/paths up to 256 points,
 *        at most one grid step per vertex. Never resize path width.
 *
 *   3. Clear steiner / BBox Fix
 *      - Delete cellView steiners, usually fixes annoying steiner.
 *
 *   4. Auto Menu Install
 *      - Registers a layout editor trigger so the goldFishToolkit menu
 *        appears automatically when a maskLayout window is opened.
 *
 * Menu:
 *   Layout Editor -> goldFishToolkit
 *
 * Notes:
 *   - Default behavior is to refill pins from ALL hierarchy instances.
 *   - If you only want PDK device pins, set gfPinRefillLibFilter to the
 *     PDK library names. The recursion still descends through all cells.
 *
 ***********************************************************************/


/***********************************************************************
 * Global Settings
 ***********************************************************************/

; ===== Hierarchical Pin Refill Settings =====

; Generated refill shapes are created on the same layer as the source pin,
; but with this purpose.
unless(boundp('gfPinRefillPurpose) gfPinRefillPurpose = "drawing")

; Generated refill shapes are tagged by this property.
unless(boundp('gfPinRefillPropName) gfPinRefillPropName = "goldFish_emx_pin_refill")

; nil means copy all allowed pin layers.
; Example:
;   gfPinRefillLayerFilter = '("M1" "M2" "M3" "M4" "M5" "M6" "TM" "AP" "RDL")
unless(boundp('gfPinRefillLayerFilter) gfPinRefillLayerFilter = nil)

; Layers to skip.
unless(boundp('gfPinRefillExcludeLayers) gfPinRefillExcludeLayers = '("text" "TEXT" "annotate" "ANNOTATE" "marker" "MARKER"))

; nil means copy pins from all instance libraries.
; If you only want PDK device pins, set this to your PDK library names.
; Example:
;   gfPinRefillLibFilter = '("exampleDeviceLib" "exampleIOLib")
unless(boundp('gfPinRefillLibFilter) gfPinRefillLibFilter = nil)

; Replace old results in scope only after successful, non-empty generation.
unless(boundp('gfAutoDeleteOldRefill) gfAutoDeleteOldRefill = t)

; Maximum hierarchy depth. Protects against accidental recursive hierarchy.
unless(boundp('gfMaxHierDepth) gfMaxHierDepth = 64)

; Print detailed messages.
unless(boundp('gfVerbose) gfVerbose = nil)


; ===== Snap Grid Settings =====

; Unit is layout database user unit, normally micron in Virtuoso layout.
; 0.005 means 5 nm if your layout unit is micron.
unless(boundp('gfSnapGrid) gfSnapGrid = 0.005)

; Tolerance used by off-grid checker.
unless(boundp('gfOffGridTol) gfOffGridTol = 1e-12)


; ===== Menu Settings =====

unless(boundp('gfMenuPosition) gfMenuPosition = 8)


/***********************************************************************
 * Basic Utilities
 ***********************************************************************/

procedure(gfCurrentLayoutCV()
  let((cv)
    cv = geGetEditCellView()

    unless(cv
      error("goldFishToolkit: no current edit cellView found. Open a layout window first.\n")
    )

    unless(cv~>cellViewType == "maskLayout"
      error("goldFishToolkit: current cellView is not a layout cellView.\n")
    )

    cv
  )
)


procedure(gfPtX(pt)
  xCoord(pt)
)


procedure(gfPtY(pt)
  yCoord(pt)
)


procedure(gfMakePt(x y)
  x:y
)


procedure(gfRoundToGrid(val grid)
  grid * round(float(val) / grid)
)


procedure(gfPointToGrid(pt grid)
  gfMakePt(
    gfRoundToGrid(gfPtX(pt) grid)
    gfRoundToGrid(gfPtY(pt) grid)
  )
)


procedure(gfBBoxLL(bBox)
  car(bBox)
)



procedure(gfRequireWritable(cv)
  unless(cv && cv~>cellViewType == "maskLayout" && member(cv~>mode '("w" "a"))
    error("goldFishToolkit: open an editable layout first.\n")
  )
  cv
)

procedure(gfStringMemberP(str strList)
  if(member(str strList) then t else nil)
)

procedure(gfPrintSettings()
  printf("\n")
  printf("=============== goldFishToolkit Settings ===============\n")
  printf("gfPinRefillPurpose       = %L\n" gfPinRefillPurpose)
  printf("gfPinRefillPropName      = %L\n" gfPinRefillPropName)
  printf("gfPinRefillLayerFilter   = %L\n" gfPinRefillLayerFilter)
  printf("gfPinRefillExcludeLayers = %L\n" gfPinRefillExcludeLayers)
  printf("gfPinRefillLibFilter     = %L\n" gfPinRefillLibFilter)
  printf("gfAutoDeleteOldRefill    = %L\n" gfAutoDeleteOldRefill)
  printf("gfMaxHierDepth           = %L\n" gfMaxHierDepth)
  printf("gfSnapGrid               = %L\n" gfSnapGrid)
  printf("gfOffGridTol             = %L\n" gfOffGridTol)
  printf("gfVerbose                = %L\n" gfVerbose)
  printf("=========================================================\n")
  printf("\n")
)


/***********************************************************************
 * Hierarchical Pin Refill Utilities
 ***********************************************************************/

; Refill statistics.
gfRefillStatInstScanned = 0
gfRefillStatInstCopied  = 0
gfRefillStatFigCopied   = 0
gfRefillStatSkipped     = 0


procedure(gfResetRefillStats()
  gfRefillStatInstScanned = 0
  gfRefillStatInstCopied  = 0
  gfRefillStatFigCopied   = 0
  gfRefillStatSkipped     = 0
)


procedure(gfPinLayerAllowedP(layerName)
  let((ok)

    ok = t

    unless(layerName
      ok = nil
    )

    when(ok && gfPinRefillLayerFilter
      ok = gfStringMemberP(layerName gfPinRefillLayerFilter)
    )

    when(ok && gfStringMemberP(layerName gfPinRefillExcludeLayers)
      ok = nil
    )

    ok
  )
)


procedure(gfBuildInstPath(parentPath instName)
  let((name)
    name = instName
    unless(name
      name = "<unnamed>"
    )

    if(parentPath && parentPath != "" then
      strcat(parentPath "/" name)
    else
      name
    )
  )
)


; Require the value and provenance written by both versions of this tool.
; Never delete a pin, connected shape, or a parent with attached shapes.
procedure(gfRefillFigP(fig)
  let((tag)
    tag = fig && dbFindProp(fig gfPinRefillPropName)
    tag && tag~>value == "t" && stringp(fig~>goldFish_refill_hierPath) &&
      stringp(fig~>goldFish_refill_srcCell) && !fig~>pin && !fig~>net &&
      !fig~>children && !fig~>parent
  )
)

procedure(gfDeleteFigs(figs)
  let(((count 0))
    foreach(fig figs
      if(car(errset(dbDeleteObject(fig) t)) then
        count = count + 1
      else
        warn("goldFishToolkit: could not delete %L. Inspect the layout.\n" fig)
      )
    )
    count
  )
)

procedure(gfDeleteRefillPins(@optional (cv gfCurrentLayoutCV()))
  let((count)
    gfRequireWritable(cv)
    count = gfDeleteFigs(setof(fig cv~>shapes gfRefillFigP(fig)))
    printf("goldFishToolkit: deleted %d generated shapes.\n" count)
    count
  )
)

procedure(gfTag(fig key value)
  unless(dbCreateProp(fig key "string" value)
    error("goldFishToolkit: cannot set %s on %L.\n" key fig)
  )
)

; Cache source figures once per master per invocation. Never retain OA handles
; across calls. Library filters affect the pins here, not child traversal.
procedure(gfPinSources(master state)
  let((cache sources)
    cache = state['cache]
    unless(cache[master]
      when(!gfPinRefillLibFilter || member(master~>libName gfPinRefillLibFilter)
        foreach(term master~>terminals
          foreach(pin term~>pins
            foreach(fig pin~>figs
              when(gfPinLayerAllowedP(fig~>layerName)
                if(member(fig~>objType '("rect" "polygon" "boundary" "path" "pathSeg")) then
                  sources = cons(list(fig term~>name) sources)
                else
                  gfRefillStatSkipped = gfRefillStatSkipped + 1
                  when(gfVerbose
                    printf("goldFishToolkit: skipping %s in %s/%s.\n"
                      fig~>objType master~>libName master~>cellName)
                  )
                )
              )
            )
          )
        )
      )
      ; A wrapper caches empty masters too.
      cache[master] = list(reverse(sources))
    )
    car(cache[master])
  )
)

procedure(gfEmitPin(src termName master xf path name root state)
  let((top lpp fig)
    top = state['top]
    lpp = list(src~>layerName gfPinRefillPurpose)
    fig = case(src~>objType
      ("rect" dbCreateRect(top lpp dbTransformBBox(src~>bBox xf)))
      (("polygon" "boundary")
        dbCreatePolygon(top lpp dbTransformPointList(src~>points xf)))
      ; Native copy preserves end styles, extensions, width and magnification.
      (("path" "pathSeg") dbCopyFig(src top xf))
    )
    unless(fig
      error("goldFishToolkit: cannot create %L for %s/%s.\n" lpp path termName)
    )
    ; Track immediately so an error in cleanup or tagging is recoverable.
    state['created] = cons(fig state['created])
    when(member(src~>objType '("path" "pathSeg"))
      foreach(child fig~>children
        unless(dbDeleteObject(child) error("Cannot remove copied child.\n"))
      )
      foreach(prop fig~>prop
        unless(dbDeleteObject(prop) error("Cannot remove copied property.\n"))
      )
      fig~>lpp = lpp
    )
    unless(equal(fig~>lpp lpp) && !fig~>net && !fig~>pin
      error("goldFishToolkit: unexpected layer or connectivity at %s.\n" path)
    )
    gfTag(fig gfPinRefillPropName "t")
    gfTag(fig "goldFish_refill_root" root)
    gfTag(fig "goldFish_refill_hierPath" path)
    gfTag(fig "goldFish_refill_inst" name)
    gfTag(fig "goldFish_refill_term" termName)
    gfTag(fig "goldFish_refill_srcLib" master~>libName)
    gfTag(fig "goldFish_refill_srcCell" master~>cellName)
    gfTag(fig "goldFish_refill_srcView" master~>viewName)
    gfRefillStatFigCopied = gfRefillStatFigCopied + 1
    when(gfVerbose printf("goldFishToolkit: %s/%s %L\n" path termName lpp))
    fig
  )
)

procedure(gfVisitPlacement(master name localXf parentXf parentPath root depth state)
  let((xf path sources)
    path = gfBuildInstPath(parentPath name)
    ; Concatenate once per placement, in leaf-to-top order.
    xf = if(parentXf then dbConcatTransform(localXf parentXf) else localXf)
    gfRefillStatInstScanned = gfRefillStatInstScanned + 1
    sources = gfPinSources(master state)
    when(sources
      foreach(pair sources
        gfEmitPin(car(pair) cadr(pair) master xf path name root state)
      )
      gfRefillStatInstCopied = gfRefillStatInstCopied + 1
    )
    when(master~>cellViewType == "maskLayout"
      foreach(child master~>instances
        gfVisitInstance(child xf path root depth+1 state)
      )
    )
  )
)

procedure(gfVisitInstance(inst parentXf parentPath root depth state)
  let((master active name orient offset xf)
    master = inst~>master
    active = state['active]
    name = inst~>name || "<unnamed>"
    unless(master && depth <= gfMaxHierDepth && !active[master]
      error("goldFishToolkit: missing master, cycle or depth limit at %s/%s.\n"
        parentPath name)
    )
    active[master] = t
    cond(
      (inst~>objType == "inst"
        gfVisitPlacement(master name inst~>transform parentXf parentPath root depth state)
      )
      (inst~>objType == "mosaic" && inst~>mosaicType == "simple"
        orient = list(inst~>xy car(inst~>tileArray) 1.0)
        for(row 0 inst~>rows-1
          for(col 0 inst~>columns-1
            offset = list(col * inst~>uX row * inst~>uY)
            xf = list(dbTransformPoint(offset orient) cadr(orient) 1.0)
            gfVisitPlacement(master sprintf(nil "%s[%d,%d]" name row col)
              xf parentXf parentPath root depth state)
          )
        )
      )
      (t error("goldFishToolkit: unsupported instance or mosaic %s.\n" name))
    )
    active[master] = nil
  )
)

; Old versions have only a slash-separated hierarchy path.
procedure(gfInScope(fig roots)
  let((root)
    root = fig~>goldFish_refill_root || car(parseString(fig~>goldFish_refill_hierPath "/"))
    root && roots[root]
  )
)

procedure(gfRunRefill(cv selection allP)
  let((instances roots state active old complete)
    gfRequireWritable(cv)
    gfResetRefillStats()
    instances = setof(obj selection
      obj~>cellView == cv && member(obj~>objType '("inst" "mosaic")))
    if(instances then
      state = makeTable('gfRun nil)
      state['top] = cv
      state['cache] = makeTable('gfSources nil)
      active = makeTable('gfStack nil)
      active[cv] = t
      state['active] = active
      roots = makeTable('gfRoots nil)
      foreach(inst instances
        when(inst~>name roots[inst~>name] = t)
      )
      when(gfAutoDeleteOldRefill
        old = setof(fig cv~>shapes
          gfRefillFigP(fig) && (allP || gfInScope(fig roots)))
      )
      unwindProtect(
        progn(
          foreach(inst instances
            gfVisitInstance(inst nil "" inst~>name || "<unnamed>" 0 state)
          )
          complete = t
        )
        unless(complete
          gfDeleteFigs(state['created])
          gfResetRefillStats()
          warn("goldFishToolkit: generation aborted. Old results retained.\n")
        )
      )
      if(state['created] then
        gfDeleteFigs(old)
      else
        printf("goldFishToolkit: no matching pins. Old results retained.\n")
      )
      printf("goldFishToolkit: %d placements, %d with pins, %d shapes, %d unsupported source figures.\n"
        gfRefillStatInstScanned gfRefillStatInstCopied gfRefillStatFigCopied gfRefillStatSkipped)
    else
      printf("goldFishToolkit: no applicable instances. Nothing changed.\n")
    )
    gfRefillStatFigCopied
  )
)

procedure(gfRefillSelectedPins(@optional (cv gfCurrentLayoutCV()) (selection geGetSelSet()))
  gfRunRefill(cv selection nil)
)

procedure(gfRefillAllPins(@optional (cv gfCurrentLayoutCV()))
  gfRunRefill(cv cv~>instances t)
)

; Grid operations translate entire objects. Check the same reference point
; before and after a move, and reject grids not representable in this view.
procedure(gfCheckGrid(cv grid)
  let((units)
    unless(numberp(grid) && grid > 0 && numberp(gfOffGridTol) && gfOffGridTol >= 0
           && gfOffGridTol < grid * 0.5
      error("goldFishToolkit: invalid grid %L or tolerance %L.\n" grid gfOffGridTol)
    )
    units = grid * cv~>DBUPerUU
    unless(round(units) >= 1 && abs(units - round(units)) < 1e-7
      error("goldFishToolkit: grid %L must be a whole number of DBUs.\n" grid)
    )
  )
)

procedure(gfObjectRefPoint(obj)
  when(obj
    if(member(obj~>objType '("inst" "mosaic")) then
      obj~>xy
    else
      when(obj~>bBox gfBBoxLL(obj~>bBox))
    )
  )
)

procedure(gfOnGridP(val grid @optional (tol gfOffGridTol))
  abs(val - gfRoundToGrid(val grid)) <= tol
)

procedure(gfPointOnGridP(pt grid @optional (tol gfOffGridTol))
  pt && gfOnGridP(xCoord(pt) grid tol) && gfOnGridP(yCoord(pt) grid tol)
)

; All angle comparisons use integer database units. A coincident pair
; has no direction. Never classify a short zero-length edge as horizontal.
procedure(gfDBPt(pt units)
  list(round(xCoord(pt)*units) round(yCoord(pt)*units))
)

procedure(gfEdge45P(a b)
  let((dx dy)
    dx = abs(xCoord(b)-xCoord(a))
    dy = abs(yCoord(b)-yCoord(a))
    (dx>0 || dy>0) && (dx==0 || dy==0 || dx==dy)
  )
)

procedure(gfGridVertices(obj)
  case(obj~>objType
    (("polygon" "path") obj~>points)
    ("pathSeg" list(obj~>beginPt obj~>endPt))
    ("rect" obj~>bBox)
    (t when(gfObjectRefPoint(obj) list(gfObjectRefPoint(obj))))
  )
)

procedure(gfPathOutline(obj)
  case(obj~>objType
    ("path" car(errset(dbGetPathBoundary(obj) nil)))
    ("pathSeg" obj~>boundary)
  )
)

; Each issue contains its class, geometry, 1-based index and coordinates.
; OA may include the starting point again at the end of a closed contour.
procedure(gfContourIssues(points closed kind units grid tol angles)
  let((firstPt prev prevDB currentDB issues (idx 0))
    firstPt = car(points)
    foreach(pt points
      idx = idx+1
      when(grid && !gfPointOnGridP(pt grid tol)
        issues = cons(list('grid kind idx pt) issues)
      )
      when(angles
        currentDB = gfDBPt(pt units)
        when(prev && !gfEdge45P(prevDB currentDB)
          issues = cons(list('angle kind idx-1 prev pt) issues)
        )
        prevDB = currentDB
        prev = pt
      )
    )
    when(angles && closed && prev && !equal(firstPt prev) &&
         !gfEdge45P(prevDB gfDBPt(firstPt units))
      issues = cons(list('angle kind idx prev firstPt) issues)
    )
    reverse(issues)
  )
)

procedure(gfGeometryIssues(obj @optional (grid gfSnapGrid) (angles t) (tol gfOffGridTol))
  let((ty units isPath kind issues outline)
    ty = obj~>objType
    units = obj~>cellView~>DBUPerUU
    isPath = member(ty '("path" "pathSeg"))
    kind = cond((isPath 'center) (ty=="polygon" 'polygon) (ty=="rect" 'corners) (t 'origin))
    when(grid || isPath || ty=="polygon"
      issues = gfContourIssues(gfGridVertices(obj) ty=="polygon" kind units grid tol
        angles && (isPath || ty=="polygon"))
      when(isPath
        outline = gfPathOutline(obj)
        issues = append(issues
          if(length(outline)>=3 then
            gfContourIssues(outline t 'outline units grid tol angles)
          else
            list(list('unverified 'outline 0))
          )
        )
      )
    )
    issues
  )
)

procedure(gfObjectOffGridP(obj grid @optional (tol gfOffGridTol))
  obj && gfGeometryIssues(obj grid nil tol) && t
)

procedure(gfSelectGeometryIssues(cv grid angles)
  let(((count 0) (bad 0) (selected 0) (off 0) (wrong 0) (unknown 0) issues (n 0))
    when(grid gfCheckGrid(cv grid))
    unless(cv == gfCurrentLayoutCV() error("Select in the current layout only.\n"))
    geDeselectAll()
    foreach(objects if(grid then list(cv~>instances cv~>shapes) else list(cv~>shapes))
      foreach(obj objects
        when(!obj~>parent || member(obj~>objType '("path" "pathSeg" "polygon"))
          count = count+1
          issues = gfGeometryIssues(obj grid angles)
          when(issues
            bad = bad+1
            when(errset(geSelectFig(obj) t) && geIsFigSelected(obj)
              selected = selected+1
            )
            foreach(issue issues
              case(car(issue)
                (grid off = off+1)
                (angle wrong = wrong+1)
                (t unknown = unknown+1)
              )
              n = n+1
              when(gfVerbose || n<=30
                printf("goldFishToolkit: %L %s %L %L\n" obj obj~>objType obj~>lpp issue)
              )
            )
          )
        )
      )
    )
    when(n>30 && !gfVerbose printf("First 30 issues shown. Set gfVerbose=t for all.\n"))
    printf("goldFishToolkit: %d checked, %d flagged, %d selected. Off-grid points %d, invalid edges %d, unverified outlines %d.\n"
      count bad selected off wrong unknown)
    selected
  )
)

procedure(gfSelectOffGridObjects(@optional (cv gfCurrentLayoutCV()) (grid gfSnapGrid))
  gfSelectGeometryIssues(cv grid t)
)

procedure(gfSelectNon45Edges(@optional (cv gfCurrentLayoutCV()))
  gfSelectGeometryIssues(cv nil t)
)

procedure(gfMoveFigByDelta(fig cv dx dy)
  car(errset(dbMoveFig(fig cv list(dx:dy "R0" 1.0)) t))
)

; The original snap command translates only. For routes and polygons
; refuse any move which would leave bad vertices or non-45 edges.
procedure(gfSnapChecked(obj cv grid)
  let((pt target dx dy moved routed points outline)
    when(obj && obj~>cellView == cv && !obj~>parent
          && (obj~>isShape || member(obj~>objType '("inst" "mosaic")))
      routed = member(obj~>objType '("polygon" "path" "pathSeg"))
      points = gfGridVertices(obj)
      pt = car(points)
      when(pt
        target = gfPointToGrid(pt grid)
        dx = xCoord(target) - xCoord(pt)
        dy = yCoord(target) - yCoord(pt)
        when(routed && obj~>objType!="polygon" outline = gfPathOutline(obj))
        cond(
          (routed && (gfGeometryIssues(obj nil t) ||
            !forall(v append(points outline)
              gfPointOnGridP(list(xCoord(v)+dx yCoord(v)+dy) grid)))
            printf("goldFishToolkit: %L requires vertex or outline review. No translation.\n" obj)
            nil
          )
          (gfPointOnGridP(pt grid) list(0.0 0.0))
          (t
            moved = gfMoveFigByDelta(obj cv dx dy)
            if(moved && gfPointOnGridP(car(gfGridVertices(moved)) grid) then
              when(gfObjectOffGridP(moved grid)
                warn("goldFishToolkit: %L still has off-grid coordinates after translation.\n" moved))
              list(dx dy)
            else
              warn("goldFishToolkit: move failed or grid not reached for %L.\n" obj)
              nil
            )
          )
        )
      )
    )
  )
)

; Explicit repair only. Search within one grid step (Euclidean distance)
; around each vertex in DBU. Keep each segment in its nearest octant.
procedure(gfOctant(a b)
  let((dx dy ax ay)
    dx = xCoord(b)-xCoord(a)
    dy = yCoord(b)-yCoord(a)
    ax = abs(dx)
    ay = abs(dy)
    cond(
      (ax==0 && ay==0 nil)
      (ay < ax*0.4142135623730951 if(dx>0 then 0 else 4))
      (ax < ay*0.4142135623730951 if(dy>0 then 2 else 6))
      (dx>0 if(dy>0 then 1 else 7))
      (t if(dy>0 then 3 else 5))
    )
  )
)

procedure(gfCandidatePoints(pt step)
  let((x y nx ny d choices)
    x = round(float(xCoord(pt))/step)*step
    y = round(float(yCoord(pt))/step)*step
    foreach(i '(0 -1 1)
      foreach(j '(0 -1 1)
        nx = x+i*step
        ny = y+j*step
        d = (nx-xCoord(pt))**2 + (ny-yCoord(pt))**2
        when(d<=step**2
          choices = cons(list(list(nx ny) d) choices)
        )
      )
    )
    reverse(choices)
  )
)

; A state holds a cost and a reversed chain. Only the cheapest prefix
; for a fixed first and current vertex is needed.
procedure(gfSolve45(pts step closed)
  let((candidates states next prefix prev dir best cost lastDir a b)
    candidates = foreach(mapcar pt pts gfCandidatePoints(pt step))
    lastDir = gfOctant(car(last(pts)) car(pts))
    foreach(start car(candidates)
      states = list(list(cadr(start) list(car(start))))
      prev = car(pts)
      foreach((pt choices) cdr(pts) cdr(candidates)
        dir = gfOctant(prev pt)
        next = nil
        foreach(choice choices
          prefix = nil
          b = car(choice)
          foreach(st states
            a = caadr(st)
            when(dir!=nil && gfEdge45P(a b) && gfOctant(a b)==dir &&
                 (!prefix || car(st)<car(prefix))
              prefix = st
            )
          )
          when(prefix
            cost = car(prefix)+cadr(choice)
            next = cons(list(cost cons(b cadr(prefix))) next)
          )
        )
        states = next
        prev = pt
      )
      foreach(st states
        when((!closed || (gfEdge45P(caadr(st) car(start)) &&
              gfOctant(caadr(st) car(start))==lastDir)) &&
              (!best || car(st)<car(best))
          best = st
        )
      )
    )
    when(best reverse(cadr(best)))
  )
)

; Test for crossings, nonadjacent touches, retracing and winding changes.
procedure(gfTurn(a b c)
  (xCoord(b)-xCoord(a))*float(yCoord(c)-yCoord(a)) -
    (yCoord(b)-yCoord(a))*float(xCoord(c)-xCoord(a))
)

procedure(gfCrossing(a b c d)
  max(xCoord(a) xCoord(b))>=min(xCoord(c) xCoord(d)) &&
  max(xCoord(c) xCoord(d))>=min(xCoord(a) xCoord(b)) &&
  max(yCoord(a) yCoord(b))>=min(yCoord(c) yCoord(d)) &&
  max(yCoord(c) yCoord(d))>=min(yCoord(a) yCoord(b)) &&
  gfTurn(a b c)*gfTurn(a b d)<=0 && gfTurn(c d a)*gfTurn(c d b)<=0
)

procedure(gfSimpleChain(pts closed)
  prog((chain rest tail a b c prevDir dir firstDir)
    chain = if(closed then append(pts list(car(pts))) else pts)
    rest = chain
    while(cdr(rest)
      a = car(rest)
      b = cadr(rest)
      dir = gfOctant(a b)
      when(dir==nil || (prevDir!=nil && abs(dir-prevDir)==4) return(nil))
      when(rest==chain firstDir = dir)
      prevDir = dir
      tail = cddr(rest)
      while(cdr(tail)
        c = car(tail)
        when(!(closed && rest==chain && !cddr(tail)) &&
             gfCrossing(a b c cadr(tail)) return(nil))
        tail = cdr(tail)
      )
      rest = cdr(rest)
    )
    return(!closed || abs(firstDir-prevDir)!=4)
  )
)

procedure(gfSignedArea2(pts)
  let(((area 0.0) prev)
    prev = car(last(pts))
    foreach(pt pts
      area = area+gfTurn(car(pts) prev pt)
      prev = pt
    )
    area
  )
)

procedure(gfPlan45(obj grid)
  let((units closed pts result)
    units = obj~>cellView~>DBUPerUU
    closed = obj~>objType=="polygon"
    pts = foreach(mapcar v obj~>points gfDBPt(v units))
    when(length(pts)<=256 && length(pts)>=if(closed then 3 else 2) && gfSimpleChain(pts closed)
      result = gfSolve45(pts round(grid*units) closed)
      when(result && !equal(result pts) && gfSimpleChain(result closed) &&
           (!closed || gfSignedArea2(pts)*gfSignedArea2(result)>0)
        foreach(mapcar pt result list(xCoord(pt)/float(units) yCoord(pt)/float(units)))
      )
    )
  )
)

procedure(gfWrite45(obj pts grid)
  let((original width style verified outline)
    original = obj~>points
    when(obj~>objType=="path"
      width = obj~>width
      style = obj~>pathStyle
    )
    unwindProtect(
      progn(
        obj~>points = pts
        outline = gfPathOutline(obj)
        verified = equal(obj~>points pts) && !gfGeometryIssues(obj nil t) &&
          forall(v obj~>points gfPointOnGridP(v grid)) &&
          (!width || (width==obj~>width && style==obj~>pathStyle &&
            length(outline)<=1024 &&
            gfSimpleChain(foreach(mapcar p outline gfDBPt(p obj~>cellView~>DBUPerUU)) t)))
      )
      unless(verified
        unless(errset(obj~>points = original t) && equal(obj~>points original)
          error("goldFishToolkit: restore failed on %L. Inspect before saving.\n" obj))
      )
    )
    verified
  )
)

procedure(gfFixSelectedGrid45(@optional (cv gfCurrentLayoutCV()) (grid gfSnapGrid)
                                       (selection geGetSelSet()))
  let(((fixed 0) (skipped 0) (residual 0) plan)
    gfRequireWritable(cv)
    gfCheckGrid(cv grid)
    foreach(obj selection
      cond(
        (obj~>cellView!=cv || !member(obj~>objType '("polygon" "path")) ||
         obj~>parent || obj~>children || obj~>net || obj~>pin || obj~>figGroup ||
         obj~>routeStatus=="fixed" || gfRefillFigP(obj)
          skipped = skipped+1
        )
        (gfGeometryIssues(obj grid)
          plan = gfPlan45(obj grid)
          if(plan && gfWrite45(obj plan grid) then
            fixed = fixed+1
            when(gfObjectOffGridP(obj grid)
              residual = residual+1
              printf("goldFishToolkit: %L centerline fixed, outline still off grid. Review width/end style.\n" obj)
            )
          else
            skipped = skipped+1
            printf("goldFishToolkit: %L unchanged. Check geometry, width or end style manually.\n" obj)
          )
        )
      )
    )
    printf("goldFishToolkit: %d changed, %d skipped, %d changed paths still have off-grid outlines. Recheck spacing and connectivity.\n"
      fixed skipped residual)
    fixed
  )
)

procedure(gfSnapOneObjToGrid(obj cv grid)
  gfRequireWritable(cv)
  gfCheckGrid(cv grid)
  gfSnapChecked(obj cv grid)
)

procedure(gfSnapSelectedToGrid(@optional (cv gfCurrentLayoutCV()) (grid gfSnapGrid)
                                         (selection geGetSelSet()))
  let(((moved 0) (skipped 0) result)
    gfRequireWritable(cv)
    gfCheckGrid(cv grid)
    foreach(obj selection
      result = gfSnapChecked(obj cv grid)
      cond(
        (!result skipped = skipped + 1)
        ((car(result) != 0 || cadr(result) != 0) moved = moved + 1)
      )
    )
    printf("goldFishToolkit: grid %L, %d selected, %d moved, %d skipped/failed.\n"
      grid length(selection) moved skipped)
    moved
  )
)

procedure(gfClearFlightLinesBBoxFix(@optional (cv gfCurrentLayoutCV()))
  let((count)
    gfRequireWritable(cv)
    count = gfDeleteFigs(cv~>steiners)
    when(isCallable('dbRecomputeBBox) dbRecomputeBBox(cv))
    when(isCallable('geRefresh) errset(geRefresh() t))
    printf("goldFishToolkit: deleted %d steiners.\n" count)
    count
  )
)

/***********************************************************************
 * Menu Callbacks
 ***********************************************************************/

procedure(gfCBRefillSelected()
  errset(gfRefillSelectedPins() t)
)


procedure(gfCBRefillAll()
  errset(gfRefillAllPins() t)
)


procedure(gfCBDeleteRefill()
  errset(gfDeleteRefillPins() t)
)


procedure(gfCBSelectOffGrid()
  errset(gfSelectOffGridObjects() t)
)


procedure(gfCBSnapSelected()
  errset(gfSnapSelectedToGrid() t)
)


procedure(gfCBClearFlightLines()
  errset(gfClearFlightLinesBBoxFix() t)
)


procedure(gfCBPrintSettings()
  gfPrintSettings()
)


/***********************************************************************
 * Menu Creation
 *
 * Important compatibility note:
 *   - hiCreatePulldownMenu is used in positional form:
 *       hiCreatePulldownMenu('name "Title" itemList)
 *   - Submenus are inserted by hiCreateSliderMenuItem, not by placing
 *     hiMenu@ objects directly into the parent menu list.
 ***********************************************************************/

; ===================== CSV stack and flat DSPF ========================
; Only the bundled importer is executed. Design files are parsed as data.
when(boundp('gfProbePanel) && gfProbePanel && isCallable('hiIsFormDisplayed) && hiIsFormDisplayed(gfProbePanel)
  hiFormCancel(gfProbePanel))
when(boundp('gfProbeMapping) && gfProbeMapping && hiIsFormDisplayed(gfProbeMapping)
  hiFormCancel(gfProbeMapping))
when(boundp('gfTracePanel) && gfTracePanel && hiIsFormDisplayed(gfTracePanel)
  hiFormCancel(gfTracePanel))
gfToolkitDir = let((src)
  src = simplifyFilename(get_filename(piport))
  substring(src 1 strlen(src)-strlen(rindex(src "/"))+1)
)
unless(boundp('gfStack) gfStack=nil)
unless(boundp('gfPexRows) gfPexRows=nil)
unless(boundp('gfPexDesign) gfPexDesign=nil)
unless(boundp('gfPexMap) gfPexMap=nil)
unless(boundp('gfPexOverlays) gfPexOverlays=makeTable('gfOverlays nil))
unless(boundp('gfPexMaxLabels) gfPexMaxLabels=30)
unless(boundp('gfPexLabelHeight) gfPexLabelHeight=0.20)
unless(boundp('gfSchLabelHeight) gfSchLabelHeight=0.04)
unless(boundp('gfPexUseXY) gfPexUseXY=t)
unless(boundp('gfPexFile) gfPexFile="")
unless(boundp('gfStackFile) gfStackFile="")

procedure(gfImportRows(mode path)
  let((tool src tmp status port line rows fields done)
    tool=strcat(gfToolkitDir "gfParasitics.py")
    src=simplifyFilename(path)
    unless(isFile(tool) && isFile(src) && member(mode '("dspf" "stack"))
      error("goldFishToolkit: check import path %L and helper %L.\n" src tool))
    when(index(src "'") || index(tool "'") || index(src "\n") || index(tool "\n")
      error("goldFishToolkit: unsupported quote/newline in file path.\n"))
    tmp=makeTempFileName("/tmp/gfImport")
    status=system(sprintf(nil "/usr/bin/env -u LD_LIBRARY_PATH -u LD_PRELOAD /usr/bin/python3 -I '%s' %s '%s' '%s'" tool mode src tmp))
    unless(member(status '(0 1)) && isFile(tmp)
      error("goldFishToolkit: importer failed. Check Python and permissions.\n"))
    unwindProtect(
      progn(
        port=infile(tmp)
        while(gets(line port)
          fields=parseString(line "\t\r\n")
          case(car(fields)
            ("ERROR" gfImportMessage=cadr(fields) error("goldFishToolkit: %s\n" cadr(fields)))
            ("DONE" done=t)
            (t rows=cons(fields rows))
          )
        )
      )
      progn(when(port close(port))
      deleteFile(tmp))
    )
    unless(status==0 && done && rows error("goldFishToolkit: incomplete import.\n"))
    reverse(rows)
  )
)

procedure(gfOptionalNum(s)
  when(s && s!="-" atof(s))
)

procedure(gfLoadLayerStack(path)
  let((rows layers data)
    gfStack=nil
    gfStackFile=""
    rows=gfImportRows("stack" path)
    layers=makeTable('gfLayers nil)
    foreach(row rows
      unless(car(row)=="L" && length(row)==8 error("Bad stack row %L\n" row))
      data=list(cadr(row) gfOptionalNum(nth(3 row)) gfOptionalNum(nth(4 row))
                nth(5 row) gfOptionalNum(nth(6 row)) atof(nth(7 row)))
      layers[cadr(row)]=data
      when(caddr(row)!="-"
        foreach(alias parseString(caddr(row) "|") layers[alias]=data))
    )
    gfStack=layers
    gfStackFile=simplifyFilename(path)
    printf("goldFishToolkit: %d CSV layers loaded. Lengths in um, R in ohm, C in fF, L in pH.\n" length(rows))
    length(rows)
  )
)

procedure(gfLoadDSPF(path)
  let((rows header)
    gfPexClearAll()
    when(gfProbeMapping && hiIsFormDisplayed(gfProbeMapping) hiFormCancel(gfProbeMapping))
    gfPexRows=nil
    gfPexDesign=nil
    gfPexFile=""
    gfProbeInvalid=nil
    gfProbeResetData()
    rows=gfImportRows("dspf" path)
    header=car(rows)
    unless(car(header)=="D" && length(header)==6 && cdr(rows)
      error("goldFishToolkit: incomplete DSPF summary.\n"))
    gfProbeIndex(cdr(rows))
    gfProbeMissing=atoi(nth(4 header))
    when(boundp('gfMappedDesign) && gfMappedDesign!=cadr(header) gfPexMap=nil)
    gfMappedDesign=cadr(header)
    gfPexDesign=cadr(header)
    gfPexFile=simplifyFilename(path)
    printf("DSPF %s: %d nets, %s R, %s C, %s unassigned, %s same-net C. Ctot is from *|NET, Rmax is ONE segment.\n"
      gfPexDesign length(gfPexRows) nth(2 header) nth(3 header) nth(4 header) nth(5 header))
    when(atoi(nth(4 header))>0 warn("DSPF: incomplete R or C breakdown. Inspect unmatched nodes.\n"))
    length(gfPexRows)
  )
)

procedure(gfPexClear(@optional (cv geGetEditCellView()))
  when(cv && gfPexOverlays[cv]
    errset(geDeleteHilightSet(gfPexOverlays[cv]) nil)
    gfPexOverlays[cv]=nil
    when(isCallable('geRefresh) geRefresh())
  )
  t
)

procedure(gfPexClearAll()
  gfProbeErase()
  gfTraceClean()
  foreach(key gfPexOverlays
    when(gfPexOverlays[key] errset(geDeleteHilightSet(gfPexOverlays[key]) nil))
  )
  gfPexOverlays=makeTable('gfOverlays nil)
  when(isCallable('geRefresh) geRefresh())
  t
)

procedure(gfOverlay(cv)
  gfPexClear(cv)
  gfPexOverlays[cv]=geCreateHilightSet(cv list("hilite" "drawing") nil)
  unless(gfPexOverlays[cv] error("Cannot create overlay for %L.\n" cv))
  gfPexOverlays[cv]
)

procedure(gfOverlayLabel(hl pt text height)
  geAddHilightLabel(hl pt text "lowerLeft" "R0" "stick" height nil)
)

procedure(gfPexName(name viewType)
  let((entry)
    entry=assoc(name gfPexMap)
    if(entry then if(viewType=="schematic" then caddr(entry) else cadr(entry)) else name)
  )
)

procedure(gfPexShow(cv filter)
  let((layout hl name net figs pt pt2 label height (shown 0) (missing 0) (limited 0) xy)
    layout=cv~>cellViewType=="maskLayout"
    height=if(layout then gfPexLabelHeight else gfSchLabelHeight)
    hl=gfOverlay(cv)
    foreach(row gfPexRows
      when(!filter || filter=="" || filter==cadr(row)
        name=gfPexName(cadr(row) cv~>cellViewType)
        net=when(name dbFindNetByName(cv name))
        figs=when(net setof(f net~>figs f~>bBox && f~>objType!="label"))
        xy=layout && gfPexUseXY && nth(9 row)!="-"
        when(xy && cv~>bBox
          xy=xCoord(car(cv~>bBox))<=atof(nth(9 row)) && xCoord(cadr(cv~>bBox))>=atof(nth(9 row)) &&
             yCoord(car(cv~>bBox))<=atof(nth(10 row)) && yCoord(cadr(cv~>bBox))>=atof(nth(10 row)))
        pt=cond(
          (xy list(atof(nth(9 row)) atof(nth(10 row))))
          (figs centerBox(car(figs)~>bBox))
        )
        pt2=when(xy && nth(11 row)!="-" list(atof(nth(11 row)) atof(nth(12 row))))
        cond(
          (!pt
            missing=missing+1
            when(gfVerbose || missing<=10 printf("DSPF: no anchor for %s -> %L in %s.\n" cadr(row) name cv~>viewName))
          )
          (shown>=gfPexMaxLabels limited=limited+1)
          (t
            label=sprintf(nil "%s C=%.4gfF Rmax=%s" cadr(row) atof(caddr(row))
              if(nth(5 row)=="-" then "N/A" else sprintf(nil "%.4gohm" atof(nth(5 row)))))
            when(pt2 && !equal(pt pt2) geAddHilightLine(hl list(pt pt2)))
            when(filter && filter!="" foreach(f figs geAddHilightFig(hl f nil)))
            if(gfOverlayLabel(hl pt label height) then
              shown=shown+1
              printf("%s %s Cg=%sfF Cc=%sfF strongest=%s/%sfF Rsegments=%s anchor=%L\n"
                cv~>viewName label nth(3 row) nth(4 row) nth(7 row) nth(8 row) nth(6 row) pt)
            else missing=missing+1)
          )
        )
      )
    )
    hl~>enable=t
    printf("DSPF %s/%s: %d labeled, %d missing, %d over limit.\n" cv~>cellName cv~>viewName shown missing limited)
    shown
  )
)

procedure(gfAnnotateBoth(@optional (filter "") (base geGetEditCellView()))
  let((cv seen (total 0))
    unless(gfPexRows && base && base~>cellName==gfPexDesign
      error("DSPF: load the matching top cell first. Loaded design=%L.\n" gfPexDesign))
    when(filter && filter!="" && !exists(row gfPexRows cadr(row)==filter)
      error("DSPF: unknown net %s.\n" filter))
    foreach(win remove(hiGetCIWindow() hiGetWindowList('window))
      cv=car(errset(geGetEditCellView(win) nil))
      when(cv && !member(cv seen) && cv~>libName==base~>libName &&
           cv~>cellName==gfPexDesign && member(cv~>cellViewType '("schematic" "maskLayout"))
        seen=cons(cv seen)
        total=total+gfPexShow(cv filter)
      )
    )
    geRefresh()
    printf("DSPF: %d open views, %d annotations.\n" length(seen) total)
    total
  )
)

; Electrical values for a single uniform trace. A single isolated strip
; inductance is reported only for a sufficiently long straight conductor.
procedure(gfTraceRC(layer len width @optional (straight t))
  let((row rs thick ca r c ind)
    unless(gfStack error("Load LayerStack.csv first.\n"))
    row=gfStack[layer]
    when(row && len>0 && width>0
      rs=cadr(row)
      thick=caddr(row)
      ca=nth(4 row)
      when(rs r=rs*len/float(width))
      when(ca c=len*(width*ca+nth(5 row)))
      when(straight && thick && len>=10*(width+thick)
        ind=0.2*len*(log(2.0*len/(width+thick))+0.5+0.2235*(width+thick)/len)
      )
      list(r c ind nth(3 row))
    )
  )
)

procedure(gfTraceSize(fig)
  let((pts prev (len 0.0) width box x y straight)
    case(fig~>objType
      (("path" "pathSeg")
        pts=gfGridVertices(fig)
        width=fig~>width
        straight=length(pts)==2
        foreach(pt pts
          when(prev len=len+sqrt((xCoord(pt)-xCoord(prev))**2+(yCoord(pt)-yCoord(prev))**2))
          prev=pt
        )
      )
      ("rect"
        box=fig~>bBox
        x=xCoord(cadr(box))-xCoord(car(box))
        y=yCoord(cadr(box))-yCoord(car(box))
        len=max(x y)
        width=min(x y)
        straight=t
      )
    )
    when(width && width>0 && len>0 list(len width straight))
  )
)

procedure(gfFmt(val unit)
  if(val then sprintf(nil "%.4g%s" val unit) else "N/A")
)

procedure(gfEstimateSelected(@optional (cv gfCurrentLayoutCV()) (selection geGetSelSet()))
  let((hl size result text (count 0))
    unless(gfStack error("Load LayerStack.csv first.\n"))
    unless(selection error("Select rect, path or pathSeg in layout.\n"))
    hl=gfOverlay(cv)
    foreach(fig selection
      size=when(fig~>cellView==cv gfTraceSize(fig))
      result=when(size gfTraceRC(fig~>layerName car(size) cadr(size) caddr(size)))
      if(result then
        text=sprintf(nil "R=%s C[%s]=%s Liso=%s" gfFmt(car(result) "ohm") nth(3 result)
          gfFmt(cadr(result) "fF") gfFmt(caddr(result) "pH"))
        printf("EST %s %L L=%gum W=%gum %s\n" fig~>layerName fig car(size) cadr(size) text)
        when(gfOverlayLabel(hl centerBox(fig~>bBox) text gfPexLabelHeight) count=count+1)
      else
        printf("EST skip %L %L: unsupported geometry or unmapped layer.\n" fig fig~>layerName)
      )
    )
    hl~>enable=t
    geRefresh()
    printf("EST: %d labeled. Per shape, DC and assumed reference plane only.\n" count)
    count
  )
)

; Net Inspector: all imported names are data, never SKILL expressions.
unless(boundp('gfProbeEpoch) gfProbeEpoch=0)
gfProbeEpoch=gfProbeEpoch+1
gfProbePanel=nil
gfProbeMapping=nil
gfProbeInvalid=nil
gfProbeMarks=nil
gfProbeLast=nil
gfProbeCurrent=nil
gfProbeSide=nil
gfProbeLib=nil
gfProbeCell=nil
gfProbeBox=nil
gfProbeWin=nil
gfProbeBusy=nil
gfProbeManual=nil
gfProbePeer=nil

procedure(gfProbeResetData()
  gfProbeRows=makeTable('gfProbeRows nil)
  gfProbePairs=makeTable('gfProbePairs nil)
  gfProbePoints=makeTable('gfProbePoints nil)
  gfProbeMissing=0
  gfProbeLast=nil
  gfProbeCurrent=nil
  gfProbeManual=nil
  gfProbePeer=nil
)

procedure(gfProbeIndex(records)
  let((name data pts names)
    foreach(rec records
      name=cadr(rec)
      case(car(rec)
        ("N"
          unless(length(rec)==13 error("Invalid DSPF summary.\n"))
          gfProbeRows[name]=rec
          names=cons(rec names))
        ("P"
          unless(length(rec)==5 error("Invalid coupling record.\n"))
          gfProbePairs[name]=cons(cddr(rec) gfProbePairs[name]))
        ("X"
          data=cddr(rec)
          pts=gfProbePoints[name]
          while(cdr(data)
            pts=cons(list(atof(car(data)) atof(cadr(data))) pts)
            data=cddr(data))
          gfProbePoints[name]=pts)
        (t error("Unexpected DSPF data.\n"))
      )
    )
    unless(names error("Missing DSPF net records.\n"))
    gfPexRows=reverse(names)
    foreach(rec gfPexRows
      name=cadr(rec)
      gfProbePairs[name]=reverse(gfProbePairs[name]))
  )
)
unless(boundp('gfProbeRows)
  gfProbeResetData()
  when(gfPexRows gfProbeIndex(gfPexRows))
)

procedure(gfProbeErase()
  foreach(mark gfProbeMarks errset(geDeleteHilightSet(mark) nil))
  gfProbeMarks=nil
  gfProbeBox=nil
  gfProbeWin=nil
  when(isCallable('geRefresh) geRefresh())
  t
)

procedure(gfProbeNetNames(objects)
  let((net names)
    foreach(obj objects
      net=case(obj~>objType
        ("net" obj)
        (("inst" "mosaic") nil)
        (t obj~>net || obj~>parent~>net))
      when(net && net~>name && !member(net~>name names) names=cons(net~>name names))
    )
    names
  )
)

; Resolve an OA selection back to a DSPF net without guessing case or bus syntax.
procedure(gfProbeResolve(oaName @optional (viewType "schematic"))
  let((names)
    when(gfProbeRows[oaName] && gfPexName(oaName viewType)==oaName
      names=list(oaName))
    foreach(entry gfPexMap
      when(if(viewType=="schematic" then caddr(entry) else cadr(entry))==oaName &&
           gfProbeRows[car(entry)] && !member(car(entry) names)
        names=cons(car(entry) names)))
    names
  )
)

procedure(gfProbePeers(name limit)
  let((rows (i 0) total ff fraction rest pair)
    total=atof(nth(4 gfProbeRows[name]))
    rest=gfProbePairs[name]
    while(rest && i<limit
      pair=car(rest)
      rest=cdr(rest)
      when(pair
        i=i+1
        ff=atof(cadr(pair))
        fraction=if(total>0 then sprintf(nil "%.2f%%" 100.0*ff/total) else "-")
        rows=cons(list(sprintf(nil "%d" i) car(pair) sprintf(nil "%.6g" ff) fraction caddr(pair)) rows)
      )
    )
    reverse(rows)
  )
)

procedure(gfProbeViews()
  let((cv seen views)
    foreach(win remove(hiGetCIWindow() hiGetWindowList('window))
      cv=car(errset(geGetEditCellView(win) nil))
      when(cv && cv~>libName==gfProbeLib && cv~>cellName==gfProbeCell &&
           member(cv~>cellViewType '("schematic" "maskLayout")) && !member(cv seen)
        views=cons(list(win cv cv~>cellViewType) views)
        seen=cons(cv seen))
    )
    reverse(views)
  )
)

procedure(gfProbeExtend(win box)
  let((a b c d)
    when(!gfProbeWin || gfProbeWin==win
      gfProbeWin=win
      if(!gfProbeBox then gfProbeBox=box else
        a=car(gfProbeBox)
        b=cadr(gfProbeBox)
        c=car(box)
        d=cadr(box)
        gfProbeBox=list(list(min(xCoord(a) xCoord(c)) min(yCoord(a) yCoord(c)))
                        list(max(xCoord(b) xCoord(d)) max(yCoord(b) yCoord(d))))
      )
    )
  )
)

procedure(gfProbeInside(pt box)
  box && xCoord(pt)>=xCoord(car(box)) && xCoord(pt)<=xCoord(cadr(box)) &&
    yCoord(pt)>=yCoord(car(box)) && yCoord(pt)<=yCoord(cadr(box))
)

; Different highlight sets for the source net and its selected neighbor.
; Without OA connectivity, dots are sampled DSPF locations, not traced metal.
procedure(gfProbeDraw(view name peerP)
  let((win cv layout mapped net figs hl row anchor text ht pts anchorBox bounds (count 0) (dots 0))
    win=car(view)
    cv=cadr(view)
    layout=caddr(view)=="maskLayout"
    row=gfProbeRows[name]
    mapped=gfPexName(name cv~>cellViewType)
    net=when(mapped dbFindNetByName(cv mapped))
    figs=when(net setof(f net~>figs f~>bBox && !member(f~>objType '("label" "textDisplay"))))
    hl=geCreateHilightSet(cv list(if(peerP then "y3" else "y0") "drawing") nil)
    unless(hl error("Cannot create net highlight.\n"))
    gfProbeMarks=cons(hl gfProbeMarks)
    foreach(f figs
      when(car(errset(geAddHilightFig(hl f nil) nil))
        count=count+1
        unless(anchor
          anchorBox=f~>bBox
          anchor=centerBox(anchorBox))
        when(layout gfProbeExtend(win f~>bBox))
      )
    )
    when(layout && !anchor && gfProbePanel->xyFallback->value && row
      pts=gfProbePoints[name]
      when(!pts && nth(9 row)!="-"
        pts=list(list(atof(nth(9 row)) atof(nth(10 row)))))
      foreach(pt pts
        when(gfProbeInside(pt cv~>bBox) && geAddHilightDot(hl pt 6 6)
          dots=dots+1
          unless(anchor anchor=pt)
          gfProbeExtend(win list(pt pt))))
    )
    when(anchor && gfProbePanel->drawLabels->value
      ht=if(layout then gfPexLabelHeight else gfSchLabelHeight)
      text=cond(
        (peerP sprintf(nil "%s  Cc=%s fF" name cadr(assoc(name gfProbePairs[gfProbeCurrent]))))
        (row sprintf(nil "%s  C=%.4g fF  Rmax=%s" name atof(caddr(row)) gfFmt(gfOptionalNum(nth(5 row)) " ohm")))
        (t name))
      ; Place labels above the first highlighted figure, away from native
      ; wire names. Limit their height to leave space for long net names.
      bounds=hiGetViewBBox(win)
      when(bounds
        ht=min((xCoord(cadr(bounds))-xCoord(car(bounds)))/float(max(35 strlen(text)*2))
           (yCoord(cadr(bounds))-yCoord(car(bounds)))/65.0))
      anchor=list(xCoord(anchor) if(anchorBox then yCoord(cadr(anchorBox))+0.4*ht
                                      else yCoord(anchor)+0.4*ht))
      geAddHilightLabel(hl anchor text "lowerCenter" "R0" "stick" ht nil))
    hl~>enable=t
    list(count dots)
  )
)

procedure(gfProbeRender(views)
  let((form (nf 0) (nd 0) (ns 0) (np 0) (sp 0) (dp 0) hasSch hasLayout result)
    form=gfProbePanel
    gfProbeErase()
    foreach(view views
      result=gfProbeDraw(view gfProbeCurrent nil)
      if(caddr(view)=="schematic" then
        hasSch=t
        ns=ns+car(result)
      else
        hasLayout=t
        nf=nf+car(result)
        nd=nd+cadr(result))
      when(gfProbePeer
        result=gfProbeDraw(view gfProbePeer t)
        if(caddr(view)=="schematic" then sp=sp+car(result)
          else np=np+car(result) dp=dp+cadr(result)))
    )
    geRefresh()
    form->notice->value=strcat(
      cond((!hasLayout "Open layout")
           (nf>0 sprintf(nil "Layout: %d" nf))
           (nd>0 sprintf(nil "Layout: DSPF points only (%d)" nd))
           (t "No layout shapes"))
      "   |   "
      cond((!hasSch "Open schematic")
           (ns>0 sprintf(nil "Schematic: %d" ns))
           (t "No schematic wires"))
      if(gfProbePeer then sprintf(nil "   |   %s: L %d / S %d%s" gfProbePeer np sp
        if(dp>0 then sprintf(nil " / %d points" dp) else "")) else "")
      if(gfProbeMissing>0 then sprintf(nil "   |   %d unassigned RC" gfProbeMissing) else ""))
    t
  )
)

procedure(gfProbeEmpty(message)
  let((form)
    form=gfProbePanel
    gfProbeBusy=t
    gfProbeErase()
    gfProbeCurrent=nil
    gfProbePeer=nil
    form->activeName->value=""
    form->ctot->value="-"
    form->cg->value="-"
    form->cc->value="-"
    form->peak->value="-"
    form->segments->value="-"
    form->neighbors->choices=nil
    form->notice->value=message
    gfProbeBusy=nil
  )
)

procedure(gfProbeShow(name views)
  let((form row)
    form=gfProbePanel
    row=gfProbeRows[name]
    gfProbeBusy=t
    gfProbeCurrent=name
    gfProbePeer=nil
    form->activeName->value=strcat(
      cond((gfProbeManual "DSPF") (gfProbeSide=="maskLayout" "Layout") (t "Schematic"))
      "   |   " name)
    form->ctot->value=if(row then gfFmt(atof(caddr(row)) " fF") else "-")
    form->cg->value=if(row then gfFmt(atof(nth(3 row)) " fF") else "-")
    form->cc->value=if(row then gfFmt(atof(nth(4 row)) " fF") else "-")
    form->peak->value=if(row then gfFmt(gfOptionalNum(nth(5 row)) " ohm") else "-")
    form->segments->value=if(row then nth(6 row) else "-")
    form->neighbors->choices=when(row gfProbePeers(name form->limit->value))
    gfProbeBusy=nil
    gfProbeRender(views)
    unless(row
      form->notice->value=strcat(form->notice->value
        if(gfPexDesign then "   |   No DSPF match. Check names." else "   |   Load DSPF for RC.")))
  )
)

; Keep object IDs as well as names. Selecting a new segment of the same
; net can take control back from the other view. Highlights never select.
procedure(gfProbeSnapshot(views kind)
  let((view objects)
    view=car(setof(v views caddr(v)==kind))
    when(view
      objects=geGetSelSet(car(view))
      when(objects list(gfProbeNetNames(objects) objects)))
  )
)

; Only a changed, nonempty selection takes control. Clearing the source
; clears its display even if the other editor still has a stale selection.
procedure(gfProbeChanged(oldSch oldLay sch lay preferred)
  let((s l)
    s=sch && !equal(sch oldSch)
    l=lay && !equal(lay oldLay)
    cond((s && l preferred) (s "schematic") (l "maskLayout") (t nil))
  )
)

procedure(gfProbePoll(force @optional requested)
  let((form views sch lay key preferred changed snapshot names resolved name refreshOnly oldViews)
    form=gfProbePanel
    views=gfProbeViews()
    sch=gfProbeSnapshot(views "schematic")
    lay=gfProbeSnapshot(views "maskLayout")
    key=list(sch lay views gfPexDesign gfPexFile)
    when(force || !equal(key gfProbeLast)
      preferred=gfProbeSide
      when(gfProbeLast && sch && lay
        foreach(v views
          when(car(v)==hiGetCurrentWindow() preferred=caddr(v))))
      changed=gfProbeChanged(car(gfProbeLast) cadr(gfProbeLast) sch lay preferred)
      when(requested || changed
        gfProbeSide=requested || changed)
      snapshot=if(gfProbeSide=="maskLayout" then lay else sch)
      names=car(snapshot)
      ; Preserve peer selection when the inactive window deselects or opens.
      oldViews=caddr(gfProbeLast)
      refreshOnly=!force && gfProbeLast && !changed &&
        equal(snapshot if(gfProbeSide=="maskLayout" then cadr(gfProbeLast) else car(gfProbeLast)))
      when(!force && !refreshOnly gfProbeManual=nil)
      gfProbeLast=key
      cond(
        (gfProbeInvalid gfProbeEmpty(gfProbeInvalid))
        (gfPexDesign && gfPexDesign!=gfProbeCell
          gfProbeEmpty(sprintf(nil "DSPF top %s does not match %s." gfPexDesign gfProbeCell)))
        (refreshOnly
          when(gfProbeCurrent && !equal(views oldViews) gfProbeRender(views)))
        (gfProbeManual gfProbeShow(gfProbeManual views))
        (!snapshot gfProbeEmpty("Select one connected shape in layout or a wire in schematic."))
        (!names gfProbeEmpty("No OA net on this selection. Pick a connected shape or use Inspect net."))
        (cdr(names) gfProbeEmpty("Multiple nets selected. Select just one net."))
        (t
          resolved=gfProbeResolve(car(names) gfProbeSide)
          cond(
            (cdr(resolved) gfProbeEmpty("Ambiguous OA name. Check Map names or use Inspect net."))
            (!resolved && gfProbeRows[car(names)]
              gfProbeEmpty("This DSPF name maps to a different OA net. Check Map names."))
            (t
              name=car(resolved) || car(names)
              gfProbeShow(name views))
          )
        )
      )
    )
    t
  )
)

procedure(gfProbeTick(epoch)
  when(epoch==gfProbeEpoch && gfProbePanel
    if(hiIsFormDisplayed(gfProbePanel) then
      when(!gfProbeBusy && gfProbePanel->follow->value
        unless(errset(gfProbePoll(nil) t)
          gfProbeBusy=nil
          gfProbePanel->follow->value=nil
          gfProbeEmpty("Sync paused. Check open views and use Read layout or Read schematic.")))
      hiRegTimer(sprintf(nil "gfProbeTick(%d)" epoch) 3)
    else
      gfProbeErase()
    )
  )
)

procedure(gfProbeOptions()
  when(!gfProbeBusy && gfProbePanel && hiIsFormDisplayed(gfProbePanel) && gfProbeCurrent
    gfProbeRender(gfProbeViews()))
)
procedure(gfProbeRead(@optional requested)
  gfProbeManual=nil
  gfProbePoll(t requested)
)

procedure(gfProbeClear()
  gfProbeManual=nil
  gfProbeEmpty("Cleared. Select a net or use Read layout or Read schematic.")
)

procedure(gfProbeZoom()
  let((box a b pad)
    box=gfProbeBox
    if(box && member(gfProbeWin hiGetWindowList('window)) then
      a=car(box)
      b=cadr(box)
      pad=max(0.5 0.12*max(xCoord(b)-xCoord(a) yCoord(b)-yCoord(a)))
      hiRaiseWindow(gfProbeWin)
      hiZoomIn(gfProbeWin list(list(xCoord(a)-pad yCoord(a)-pad) list(xCoord(b)+pad yCoord(b)+pad)))
      gfProbeRender(gfProbeViews())
    else
      gfProbePanel->notice->value="No highlighted layout shapes or DSPF points to fit.")
  )
)

procedure(gfProbeChoose()
  let((name)
    name=gfProbePanel->findNet->value
    if(gfProbeRows[name] then
      gfProbeManual=name
      gfProbePoll(t)
    else gfProbePanel->notice->value="Pick an exact DSPF net name first.")
  )
)

procedure(gfProbePickPeer(@rest args)
  let((idx peer)
    when(!gfProbeBusy && gfProbeCurrent
      idx=car(gfProbePanel->neighbors->value)
      peer=when(integerp(idx) cadr(nth(idx gfProbePanel->neighbors->choices)))
      when(peer && gfProbeRows[peer]
        gfProbePeer=peer
        gfProbeRender(gfProbeViews())))
  )
)

procedure(gfProbeFocusPeer()
  if(gfProbePeer then
    gfProbeManual=gfProbePeer
    gfProbePoll(t)
  else
    gfProbePanel->notice->value="Select a row in the coupling table first.")
)

; The new editor can finish mapping after deOpenCellView returns.
procedure(gfProbeFront(epoch)
  when(epoch==gfProbeEpoch && gfProbePanel && hiIsFormDisplayed(gfProbePanel)
    hiDisplayForm(gfProbePanel))
)

procedure(gfProbeOpenView(kind viewName)
  let((view)
    view=car(setof(v gfProbeViews() caddr(v)==kind))
    if(view then hiRaiseWindow(car(view)) else
      if(ddGetObj(gfProbeLib gfProbeCell viewName) then
        deOpenCellView(gfProbeLib gfProbeCell viewName kind nil "r")
      else
        gfProbePanel->notice->value=sprintf(nil "No %s view found. Open the target manually." viewName)))
    when(exists(v gfProbeViews() caddr(v)==kind)
      if(gfProbeCurrent then gfProbeRender(gfProbeViews()) else gfProbePoll(t))
      hiRegTimer(sprintf(nil "gfProbeFront(%d)" gfProbeEpoch) 5)))
)
procedure(gfProbeOpenLayout() gfProbeOpenView("maskLayout" "layout"))
procedure(gfProbeOpenSchematic() gfProbeOpenView("schematic" "schematic"))

procedure(gfProbeSyncFile()
  let((form)
    form=gfProbePanel
    form->pathDSPF->value=gfPexFile
    form->findNet->items=cons("" foreach(mapcar rec gfPexRows cadr(rec)))
    form->findNet->value=""
    form->designInfo->value=sprintf(nil "%s / %s    |    %s" gfProbeLib gfProbeCell
       if(gfPexDesign then sprintf(nil "%s: %d DSPF nets, %d unassigned RC"
         gfPexDesign length(gfPexRows) gfProbeMissing) else "No DSPF loaded"))
  )
)

procedure(gfProbeImport()
  let((file ok)
    file=gfProbePanel->pathDSPF->value
    gfProbeBusy=t
    gfImportMessage="Cannot read DSPF. Check the path, file contents and Python helper."
    ok=errset(gfLoadDSPF(file) nil)
    gfProbeSyncFile()
    gfProbeBusy=nil
    if(ok then gfProbeRead() else
      gfProbeInvalid=gfImportMessage
      gfProbePanel->pathDSPF->value=file
      gfProbeEmpty(gfImportMessage))
  )
)

procedure(gfProbeLimit()
  when(gfProbePanel && hiIsFormDisplayed(gfProbePanel) && gfProbeCurrent && !gfProbeBusy
    gfProbeShow(gfProbeCurrent gfProbeViews()))
)

procedure(gfProbeButton(sym text cb)
  hiCreateButton(?name sym ?buttonText text ?callback cb)
)

procedure(gfProbeOutput(sym)
  hiCreateStringField(?name sym ?editable nil ?value "")
)

procedure(gfProbeControls()
  let((path search table source tools stats totals actions row)
    path=hiCreateFileSelectorField(?name 'pathDSPF ?mode 'existingFile ?value gfPexFile)
    path->hiFileDialogFilter="DSPF (*.dspf *.DSPF *.pex.netlist *.spf);;All files (*)"
    path->hiFileDialogCaption="Select a flat DSPF netlist"
    search=hiCreateComboField(?name 'findNet ?items list("") ?value "" ?editable t)
    search->insertPolicy='NoInsert
    source=hiCreateVerticalBoxLayout('inputs ?frame "Design and extraction" ?spacing 5 ?items list(
      gfProbeOutput('designInfo)
      hiCreateHorizontalBoxLayout('srcFile ?items list(list(path 'stretch 1)
        gfProbeButton('importBtn "Load DSPF" "gfProbeImport()")))
      hiCreateHorizontalBoxLayout('searchRow ?items list(list(search 'stretch 1)
        gfProbeButton('findBtn "Inspect net" "gfProbeChoose()")
        gfProbeButton('mapBtn "Map names..." "gfProbeEditMap()")))))
    tools=hiCreateHorizontalBoxLayout('syncTools ?items list(
      hiCreateBooleanButton(?name 'follow ?buttonText "Auto sync" ?value t)
      gfProbeButton('readLay "Read layout" "gfProbeRead(\"maskLayout\")")
      gfProbeButton('readBtn "Read schematic" "gfProbeRead(\"schematic\")")
      gfProbeButton('openBtn "Open layout" "gfProbeOpenLayout()")
      gfProbeButton('openSch "Open schematic" "gfProbeOpenSchematic()")
      gfProbeButton('zoomBtn "Fit highlight" "gfProbeZoom()")))
    row=hiCreateHorizontalBoxLayout('activeRow ?items list(
      hiCreateLabel(?name 'netHeader ?labelText "Net")
      list(gfProbeOutput('activeName) 'stretch 1)
      hiCreateBooleanButton(?name 'drawLabels ?buttonText "Labels" ?value t ?callback "gfProbeOptions()")
      hiCreateBooleanButton(?name 'xyFallback ?buttonText "DSPF points if no shapes" ?value t ?callback "gfProbeOptions()")))
    stats=hiCreateGridLayout('metrics ?spacing 6 ?items list(
      list(hiCreateLabel(?name 'totalLab ?labelText "Total C") 'row 0 'col 0)
      list(hiCreateLabel(?name 'groundLab ?labelText "Ground C") 'row 0 'col 1)
      list(hiCreateLabel(?name 'coupledLab ?labelText "Coupled C") 'row 0 'col 2)
      list(hiCreateLabel(?name 'rLab ?labelText "Max segment R") 'row 0 'col 3)
      list(hiCreateLabel(?name 'countLab ?labelText "R segments") 'row 0 'col 4)
      list(gfProbeOutput('ctot) 'row 1 'col 0)
      list(gfProbeOutput('cg) 'row 1 'col 1)
      list(gfProbeOutput('cc) 'row 1 'col 2)
      list(gfProbeOutput('peak) 'row 1 'col 3)
      list(gfProbeOutput('segments) 'row 1 'col 4)))
    totals=hiCreateVerticalBoxLayout('summary ?frame "Net parasitics" ?items list(row stats))
    table=hiCreateReportField(?name 'neighbors ?selectMode 'single ?choices nil
      ?headers '(("#" 38 right string nil) ("Coupled net" 202 left string nil)
        ("Cc (fF)" 112 right string nil) ("% of Cc" 95 right string nil) ("Elements" 85 right string nil))
      ?altRowHilight t ?callback "gfProbePickPeer()")
    actions=hiCreateHorizontalBoxLayout('footer ?items list(
      gfProbeButton('traceBtn "Trace estimator..." "gfTracePanelOpen()")
      gfProbeButton('clearBtn "Clear highlights" "gfProbeClear()")
      gfProbeButton('closeBtn "Close" "hiFormCancel(gfProbePanel)")))
    hiCreateVerticalBoxLayout('root ?spacing 7 ?items list(source tools totals
      hiCreateHorizontalBoxLayout('pairBar ?items list(
        list(hiCreateLabel(?name 'peerLabel ?labelText "Coupling by net") 'stretch 1)
        hiCreateLabel(?name 'topTitle ?labelText "Top")
        hiCreateSpinBox(?name 'limit ?range '(1 1000) ?value 10 ?callback "gfProbeLimit()")
        gfProbeButton('peerBtn "Inspect selected peer" "gfProbeFocusPeer()")))
      list(table 'stretch 1) gfProbeOutput('notice) actions))
  )
)

procedure(gfProbeClose()
  gfProbeEpoch=gfProbeEpoch+1
  when(gfProbeMapping && hiIsFormDisplayed(gfProbeMapping) hiFormCancel(gfProbeMapping))
  gfProbeErase()
)

procedure(gfNetInspector()
  let((base)
    base=geGetEditCellView()
    unless(base && member(base~>cellViewType '("maskLayout" "schematic"))
      error("Open a schematic or layout first.\n"))
    when(gfProbeMapping && hiIsFormDisplayed(gfProbeMapping) hiFormCancel(gfProbeMapping))
    gfProbeLib=base~>libName
    gfProbeCell=base~>cellName
    gfProbeSide=base~>cellViewType
    gfProbeManual=nil
    gfProbeLast=nil
    gfProbeBusy=nil
    unless(gfProbePanel
      hiCreateLayoutForm('gfProbePanel "goldFishToolkit  |  Net Inspector" gfProbeControls()
        ?initialSize list(720 590) ?buttonLayout 'Empty ?dialogStyle 'modeless
        ?callback list("gfProbeClose()" "gfProbeClose()")))
    gfProbeSyncFile()
    gfProbeEpoch=gfProbeEpoch+1
    hiRegTimer(sprintf(nil "gfProbeTick(%d)" gfProbeEpoch) 3)
    hiDisplayForm(gfProbePanel)
    gfProbeRead()
  )
)


; A session mapping is keyed by DSPF name. All three names remain editable.
procedure(gfProbeMapFields(name)
  when(name
    gfProbeMapping->sourceName->value=name
    gfProbeMapping->schName->value=gfPexName(name "schematic")
    gfProbeMapping->layName->value=gfPexName(name "maskLayout"))
)

procedure(gfProbeMapAction(action)
  let((form name sch lay rec names)
    form=gfProbeMapping
    name=form->sourceName->value
    sch=form->schName->value
    lay=form->layName->value
    cond(
      (member(action '(pick pickLay))
        names=car(gfProbeSnapshot(gfProbeViews() if(action=='pick then "schematic" else "maskLayout")))
        if(length(names)==1 then
          if(action=='pick then form->schName->value=car(names) else form->layName->value=car(names))
          form->mapInfo->value="Selection copied. Check both names and apply."
        else form->mapInfo->value="Select one connected net in the requested view."))
      (action=='lookup gfProbeMapFields(name))
      (!gfProbeRows[name] form->mapInfo->value="Select an existing DSPF name.")
      (action=='save && (sch=="" || lay=="") form->mapInfo->value="Enter both OA names.")
      (t
        rec=assoc(name gfPexMap)
        when(rec gfPexMap=remove(rec gfPexMap))
        when(action=='save gfPexMap=cons(list(name lay sch) gfPexMap))
        gfProbeMapFields(name)
        form->mapRows->choices=gfPexMap
        form->mapInfo->value="Session map updated. Duplicate OA names require manual selection."
        gfProbeRead())
    )
  )
)

procedure(gfProbeSelectMapping(@rest args)
  let((idx)
    idx=car(gfProbeMapping->mapRows->value)
    when(integerp(idx) gfProbeMapFields(car(nth(idx gfProbeMapping->mapRows->choices)))))
)

procedure(gfProbeEditMap()
  let((fields initial)
    if(!gfPexRows then gfProbePanel->notice->value="Load a DSPF file to edit name mappings."
    else
      unless(gfProbeMapping
        fields=hiCreateVerticalBoxLayout('mapRoot ?items list(
          hiCreateFormLayout('mapFields ?items list(
            hiCreateComboField(?name 'sourceName ?prompt "DSPF net" ?items list("") ?editable t)
            hiCreateStringField(?name 'schName ?prompt "Schematic net")
            hiCreateStringField(?name 'layName ?prompt "Layout net")))
          hiCreateHorizontalBoxLayout('mapTools ?items list(
            gfProbeButton('lookupBtn "Look up" "gfProbeMapAction('lookup)")
            gfProbeButton('useBtn "Use schematic selection" "gfProbeMapAction('pick)")
            gfProbeButton('useLay "Use layout selection" "gfProbeMapAction('pickLay)")
            gfProbeButton('saveBtn "Apply" "gfProbeMapAction('save)")
            gfProbeButton('resetBtn "Remove" "gfProbeMapAction('remove)")))
          list(hiCreateReportField(?name 'mapRows ?choices nil ?selectMode 'single
            ?headers '(("DSPF" 150 left string nil) ("Layout" 150 left string nil)
               ("Schematic" 155 left string nil)) ?callback "gfProbeSelectMapping()") 'stretch 1)
          gfProbeOutput('mapInfo)
          gfProbeButton('closeMap "Close" "hiFormCancel(gfProbeMapping)")))
        hiCreateLayoutForm('gfProbeMapping "goldFishToolkit  |  Net mapping" fields
          ?initialSize list(640 385) ?dialogStyle 'modeless ?buttonLayout 'Empty))
      gfProbeMapping->sourceName->items=foreach(mapcar rec gfPexRows cadr(rec))
      gfProbeMapping->mapRows->choices=gfPexMap
      gfProbeMapping->mapInfo->value="Choose a DSPF net, then enter the corresponding names."
      initial=if(gfProbeCurrent && gfProbeRows[gfProbeCurrent] then gfProbeCurrent else cadr(car(gfPexRows)))
      gfProbeMapFields(initial)
      hiDisplayForm(gfProbeMapping)
    )
  )
)

; Uniform trace estimates are per object. They do not require a DSPF.
gfTracePanel=nil
gfTraceLib=nil
gfTraceCell=nil
gfTraceView=nil
gfTraceMarks=nil
procedure(gfTraceClean()
  when(gfTraceMarks errset(geDeleteHilightSet(gfTraceMarks) nil))
  gfTraceMarks=nil
  when(isCallable('geRefresh) geRefresh())
)

procedure(gfTraceImport()
  let((form result)
    form=gfTracePanel
    gfTraceClean()
    form->estimates->choices=nil
    gfImportMessage="Check the CSV filename, columns and Python helper."
    result=errset(gfLoadLayerStack(form->traceFile->value) nil)
    form->traceMsg->value=if(result then sprintf(nil "%d layers loaded. Select traces in the layout." car(result))
      else gfImportMessage)
  )
)

procedure(gfTraceRun()
  let((form win cv target selection size values rows label row (skip 0))
    form=gfTracePanel
    foreach(w remove(hiGetCIWindow() hiGetWindowList('window))
      cv=car(errset(geGetEditCellView(w) nil))
      when(cv && cv~>cellViewType=="maskLayout" && cv~>libName==gfTraceLib &&
           cv~>cellName==gfTraceCell && (!gfTraceView || cv~>viewName==gfTraceView) &&
           (!win || w==hiGetCurrentWindow())
        win=w
        target=cv))
    gfTraceClean()
    form->estimates->choices=nil
    selection=when(win geGetSelSet(win))
    cond(
      (!gfStack form->traceMsg->value="Choose a layer stack CSV and click Load CSV.")
      (!win form->traceMsg->value="Open the matching layout before estimating.")
      (!selection form->traceMsg->value="Select one or more paths, path segments or rectangles in layout.")
      (t
        gfTraceMarks=geCreateHilightSet(target list("hilite" "drawing") nil)
        foreach(fig selection
          size=when(fig~>cellView==target gfTraceSize(fig))
          values=when(size gfTraceRC(fig~>layerName car(size) cadr(size) caddr(size)))
          if(values then
            row=list(fig~>layerName sprintf(nil "%.5g" car(size)) sprintf(nil "%.5g" cadr(size))
              gfFmt(car(values) "") gfFmt(cadr(values) "") gfFmt(caddr(values) "") nth(3 values))
            rows=cons(row rows)
            label=sprintf(nil "R=%s  C=%s  Liso=%s" gfFmt(car(values) " ohm")
              gfFmt(cadr(values) " fF") gfFmt(caddr(values) " pH"))
            gfOverlayLabel(gfTraceMarks centerBox(fig~>bBox) label gfPexLabelHeight)
          else skip=skip+1)
        )
        gfTraceMarks~>enable=t
        geRefresh()
        form->estimates->choices=reverse(rows)
        form->traceMsg->value=sprintf(nil "Estimated: %d    |    Skipped: %d (unsupported geometry or unknown layer)" length(rows) skip)
      )
    )
  )
)

procedure(gfTracePanelOpen()
  let((base fields csv)
    base=geGetEditCellView()
    gfTraceLib=base~>libName
    gfTraceCell=base~>cellName
    gfTraceView=when(base~>cellViewType=="maskLayout" base~>viewName)
    unless(gfTracePanel
      csv=hiCreateFileSelectorField(?name 'traceFile ?mode 'existingFile ?value gfStackFile)
      csv->hiFileDialogFilter="Layer stack (*.csv);;All files (*)"
      fields=hiCreateVerticalBoxLayout('traceRoot ?items list(
        gfProbeOutput('traceTitle)
        hiCreateHorizontalBoxLayout('traceSrc ?items list(list(csv 'stretch 1)
          gfProbeButton('traceLoad "Load CSV" "gfTraceImport()")))
        list(hiCreateReportField(?name 'estimates ?choices nil ?selectMode 'single
          ?headers '(("Layer" 85 left string nil) ("Len (um)" 85 right string nil)
          ("W (um)" 80 right string nil) ("R (ohm)" 90 right string nil)
          ("C (fF)" 85 right string nil) ("Liso (pH)" 92 right string nil)
          ("Reference" 105 left string nil)) ?altRowHilight t) 'stretch 1)
        hiCreateLabel(?name 'traceInfo ?labelText "Per object. DC resistance, assumed reference plane and isolated straight-strip inductance.")
        gfProbeOutput('traceMsg)
        hiCreateHorizontalBoxLayout('traceButtons ?items list(
          gfProbeButton('runTrace "Estimate selection" "gfTraceRun()")
          gfProbeButton('clearTrace "Clear labels" "gfTraceClean()")
          gfProbeButton('exitTrace "Close" "hiFormCancel(gfTracePanel)")))))
      hiCreateLayoutForm('gfTracePanel "goldFishToolkit  |  Trace estimator" fields
        ?initialSize list(680 375) ?buttonLayout 'Empty ?dialogStyle 'modeless
        ?callback list("gfTraceClean()" "gfTraceClean()")))
    gfTracePanel->traceTitle->value=sprintf(nil "%s / %s   |   Layer stack" gfTraceLib gfTraceCell)
    gfTracePanel->traceFile->value=gfStackFile
    gfTracePanel->estimates->choices=nil
    gfTracePanel->traceMsg->value=if(gfStack then "Select traces and click Estimate selection."
      else "Choose a LayerStack CSV to begin.")
    hiDisplayForm(gfTracePanel)
  )
)

procedure(gfImportFormCB(form)
  case(form->mode->value
    ("LayerStack CSV" gfLoadLayerStack(form->filePath->value))
    ("DSPF"
      if(gfProbePanel && hiIsFormDisplayed(gfProbePanel) then
        gfProbePanel->pathDSPF->value=form->filePath->value
        gfProbeImport()
      else gfLoadDSPF(form->filePath->value)))
  )
  t
)

procedure(gfImportForm()
  unless(boundp('gfParForm) && gfParForm
    hiCreateAppForm(?name 'gfParForm ?formTitle "Import parasitics / layer stack"
      ?fields list(
        hiCreateCyclicField(?name 'mode ?prompt "Data type" ?choices list("DSPF" "LayerStack CSV"))
        hiCreateFileSelectorField(?mode 'existingFile ?name 'filePath ?prompt "File path" ?value "")
      )
      ?callback "gfImportFormCB(gfParForm)" ?buttonLayout 'OKCancel)
  )
  hiDisplayForm(gfParForm)
)

procedure(gfNetForm()
  unless(boundp('gfNetPick) && gfNetPick
    hiCreateAppForm(?name 'gfNetPick ?formTitle "Annotate open layout and schematic"
      ?fields list(hiCreateStringField(?name 'netName ?prompt "DSPF net (empty = all)" ?value ""))
      ?callback "gfAnnotateBoth(gfNetPick->netName->value)" ?buttonLayout 'OKCancel)
  )
  hiDisplayForm(gfNetPick)
)

procedure(gfParItems(layout)
  append(append(list(
    hiCreateMenuItem(?name 'gfInspectorItem ?itemText "Net Inspector..." ?callback "gfNetInspector()")
    hiCreateMenuItem(?name 'gfImportItem ?itemText "Load DSPF / LayerStack CSV..." ?callback "gfImportForm()")
    hiCreateMenuItem(?name 'gfBothItem ?itemText "Annotate Layout + Schematic..." ?callback "gfNetForm()"))
    list(hiCreateMenuItem(?name 'gfEstimateItem ?itemText "Trace Estimator..." ?callback "gfTracePanelOpen()")))
    list(hiCreateMenuItem(?name 'gfClearItem ?itemText "Clear All Overlays" ?callback "gfPexClearAll()")))
)

procedure(gfSchMenu(@optional args)
  list(hiCreatePulldownMenu('gfParSchematic "goldFishToolkit" gfParItems(nil)))
)

procedure(gfRegisterSch()
  let((info win cv)
    info=gfNormalizeAppInfo(car(errset(deGetAppInfo("schematic") nil)))
    when(info && !member('gfSchMenu gfPlistGet(info 'userMenuTrigList))
      deRegUserTriggers("schematic" nil 'gfSchMenu nil))
    foreach(win remove(hiGetCIWindow() hiGetWindowList('window))
      cv=car(errset(geGetEditCellView(win) nil))
      when(cv && cv~>cellViewType=="schematic" && !boundp('gfSchInspectorInstalled) &&
          member('gfParSchematic hiGetBannerMenus(win))
        hiDeleteBannerMenu(win length(hiGetBannerMenus(win))-length(member('gfParSchematic hiGetBannerMenus(win)))))
      when(cv && cv~>cellViewType=="schematic" && !member('gfParSchematic hiGetBannerMenus(win))
        hiInsertBannerMenu(win car(gfSchMenu()) min(gfMenuPosition length(hiGetBannerMenus(win)))))
    )
  )
)

procedure(gfCreateMenu()
  let((itemRefillSel itemRefillAll itemRefillDel
       itemSelectOffGrid itemAngle itemFix45 itemSnap itemClear itemSettings
       menuRefill menuUtils sliderRefill sliderUtils mainMenu)

    /***************************************************************
     * Hierarchical Pin Refill submenu
     ***************************************************************/
    itemRefillSel = hiCreateMenuItem(
      ?name 'gfMenuItemRefillSelected
      ?itemText "Refill Selected Hierarchy Pins"
      ?callback "gfCBRefillSelected()"
    )

    itemRefillAll = hiCreateMenuItem(
      ?name 'gfMenuItemRefillAll
      ?itemText "Refill All Hierarchy Pins"
      ?callback "gfCBRefillAll()"
    )

    itemRefillDel = hiCreateMenuItem(
      ?name 'gfMenuItemDeleteRefill
      ?itemText "Delete Generated Refill Shapes"
      ?callback "gfCBDeleteRefill()"
    )

    menuRefill = hiCreatePulldownMenu(
      'gfMenuHierPinRefill
      "Hierarchical Pin Refill"
      list(
        itemRefillSel
        itemRefillAll
        itemRefillDel
      )
    )

    sliderRefill = hiCreateSliderMenuItem(
      ?name 'gfMenuSliderHierPinRefill
      ?itemText "Hierarchical Pin Refill"
      ?subMenu menuRefill
    )

    /***************************************************************
     * Layout Utilities submenu
     ***************************************************************/
    itemSelectOffGrid = hiCreateMenuItem(
      ?name 'gfMenuItemSelectOffGrid
      ?itemText "Select Off-Grid or Non-45 Edges"
      ?callback "gfCBSelectOffGrid()"
    )

    itemAngle = hiCreateMenuItem(
      ?name 'gfMenuItemSelectNon45
      ?itemText "Select Non-45 Edges Only"
      ?callback "gfSelectNon45Edges()"
    )
    itemFix45 = hiCreateMenuItem(
      ?name 'gfMenuItemFix45
      ?itemText "Fix Selected Polygon / Path (Grid + 45)"
      ?callback "gfFixSelectedGrid45()"
    )
    itemSnap = hiCreateMenuItem(
      ?name 'gfMenuItemSnapSelected
      ?itemText "Snap Selected (Translate Only)"
      ?callback "gfCBSnapSelected()"
    )

    itemClear = hiCreateMenuItem(
      ?name 'gfMenuItemClearFlightLines
      ?itemText "Clear steiner / BBox Fix"
      ?callback "gfCBClearFlightLines()"
    )

    menuUtils = hiCreatePulldownMenu(
      'gfMenuLayoutUtils
      "Layout Utilities"
      list(
        itemSelectOffGrid
        itemAngle
        itemFix45
        itemSnap
        itemClear
      )
    )

    sliderUtils = hiCreateSliderMenuItem(
      ?name 'gfMenuSliderLayoutUtils
      ?itemText "Layout Utilities"
      ?subMenu menuUtils
    )

    /***************************************************************
     * Settings
     ***************************************************************/
    itemSettings = hiCreateMenuItem(
      ?name 'gfMenuItemPrintSettings
      ?itemText "Print Settings"
      ?callback "gfCBPrintSettings()"
    )

    /***************************************************************
     * Main menu
     ***************************************************************/
    mainMenu = hiCreatePulldownMenu(
      'goldFishToolkitMenu
      "goldFishToolkit"
      list(
        sliderRefill
        sliderUtils
        hiCreateSliderMenuItem(?name 'gfParSlider ?itemText "Parasitics"
          ?subMenu hiCreatePulldownMenu('gfParLayout "Parasitics" gfParItems(t)))
        itemSettings
      )
    )

    mainMenu
  )
)


; Refresh the previous version's menu once in the active layout.
; Other already-open views can use gfInstallMenu(hiGetCurrentWindow() t).

procedure(gfInstallMenu(@optional (win hiGetCurrentWindow()) (refresh nil))
  let((cv menus)
    cv = win && car(errset(geGetEditCellView(win) nil))
    when(cv && cv~>cellViewType == "maskLayout"
      menus = hiGetBannerMenus(win)
      when(refresh && member('goldFishToolkitMenu menus)
        hiDeleteBannerMenu(win length(menus)-length(member('goldFishToolkitMenu menus)))
        menus = hiGetBannerMenus(win)
      )
      unless(member('goldFishToolkitMenu menus)
        hiInsertBannerMenu(win gfCreateMenu() max(0 min(gfMenuPosition length(menus))))
      )
      if(member('goldFishToolkitMenu hiGetBannerMenus(win)) then t else nil)
    )
  )
)

; Also handle sessions that loaded a previous version with a post trigger.
procedure(gfPostInstallMenu(@optional args)
  gfInstallMenu()
)

gfLayoutAppTypes = '(
  "maskLayout"
  "maskLayoutXL"
  "maskLayoutEXL"
  "maskLayoutMXL"
  "pideLayout"
  "explorer-maskLayout"
  "maestro-maskLayout"
  "adexl-maskLayout"
  "adegxl-maskLayout"
  "analogArtist-maskLayout"
)

procedure(gfMenuTrigger(@optional (args nil))
  ; user menu trigger: return menu list
  list(gfCreateMenu())
)
/***********************************************************************
 * Trigger Debug Helpers
 *
 * Do not use info~>slot here. Some Virtuoso versions return a plist-like
 * structure, not a defstruct/user object. These helpers handle both:
 *   (nil key val key val ...)
 * and:
 *   ((nil key val key val ...))
 ***********************************************************************/

procedure(gfPlistGet(pl key)
  let((tail)
    tail = member(key pl)

    if(tail then
      cadr(tail)
    else
      nil
    )
  )
)


procedure(gfNormalizeAppInfo(raw)
  ; deGetAppInfo may return ((nil key val ...)).
  ; Peel one or more wrapper lists.
  while(listp(raw) && listp(car(raw)) && car(raw)
    raw = car(raw)
  )

  raw
)


procedure(gfCheckOneMenuTrigger(app)
  let((res raw pl)

    res = errset(deGetAppInfo(app) nil)

    if(res then
      raw = car(res)
      pl = gfNormalizeAppInfo(raw)

      printf("\n========== %s ==========\n" app)
      printf("raw deGetAppInfo = %L\n" raw)

      if(listp(pl) then
        printf("userMenuTrigList          = %L\n" gfPlistGet(pl 'userMenuTrigList))
        printf("userPostInstallTrigList   = %L\n" gfPlistGet(pl 'userPostInstallTrigList))
        printf("_userMenuTrigList         = %L\n" gfPlistGet(pl '_userMenuTrigList))
        printf("_userPostInstallTrigList  = %L\n" gfPlistGet(pl '_userPostInstallTrigList))
        printf("userMenuTrigger           = %L\n" gfPlistGet(pl 'userMenuTrigger))
        printf("userPostInstallTrigger    = %L\n" gfPlistGet(pl 'userPostInstallTrigger))
      else
        printf("goldFishToolkit: app info is not a plist-like list, skip slot parsing.\n")
      )
    else
      warn("goldFishToolkit: deGetAppInfo failed for %s\n" app)
    )

    t
  )
)


procedure(gfCheckMenuTrigger()
  foreach(app gfLayoutAppTypes
    gfCheckOneMenuTrigger(app)
  )

  t
)
procedure(gfRegisterMenuTriggers()
  let((info)
    foreach(app gfLayoutAppTypes
      info = gfNormalizeAppInfo(car(errset(deGetAppInfo(app) nil)))
      when(info && listp(info) && !member('gfMenuTrigger gfPlistGet(info 'userMenuTrigList))
        unless(car(errset(deRegUserTriggers(app nil 'gfMenuTrigger nil) t))
          warn("goldFishToolkit: cannot register menu for %s.\n" app)
        )
      )
    )
    gfInstallMenu(hiGetCurrentWindow() !boundp('gfMenuWithInspector))
    gfMenuWithInspector = t
    t
  )
)

when(isCallable('deRegUserTriggers) && isCallable('hiGetCurrentWindow)
  gfRegisterMenuTriggers()
  gfRegisterSch()
  gfSchInspectorInstalled=t
)
printf("goldFishToolkit loaded. Use gfPrintSettings() to inspect options.\n")
