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
 *   4. Create Stair Line
 *      - GUI utility to create a 45-degree tapered stair-step polygon
 *        for power FET routing. Pick a corner or specify coordinates.
 *      - Optional bindkey: Layout <Key>% -> gfStairLineGUI()
 *
 *   5. Auto Menu Install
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


; ===== Stair Line Settings =====

unless(boundp('gfStairLineDefaultLongSide)   gfStairLineDefaultLongSide   = 70.0)
unless(boundp('gfStairLineDefaultShortSide)  gfStairLineDefaultShortSide  = 10.0)
unless(boundp('gfStairLineDefaultLineLength) gfStairLineDefaultLineLength = 400.0)
unless(boundp('gfStairLineDefaultStep)       gfStairLineDefaultStep       = 6)
unless(boundp('gfStairLinePlaceByPaste)      gfStairLinePlaceByPaste      = t)
unless(boundp('gfInstallStairLineBindKey)    gfInstallStairLineBindKey    = t)
unless(boundp('gfStairLineBindKey)           gfStairLineBindKey           = "<Key>%")

unless(boundp('gfStairLineTargetWin) gfStairLineTargetWin = nil)
unless(boundp('gfStairLineTargetCV)  gfStairLineTargetCV  = nil)
unless(boundp('gfStairLineFormTech)  gfStairLineFormTech  = nil)
unless(boundp('gfStairLineFormWin)   gfStairLineFormWin   = nil)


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
  printf("gfStairLineDefaultLongSide   = %L\n" gfStairLineDefaultLongSide)
  printf("gfStairLineDefaultShortSide  = %L\n" gfStairLineDefaultShortSide)
  printf("gfStairLineDefaultLineLength = %L\n" gfStairLineDefaultLineLength)
  printf("gfStairLineDefaultStep       = %L\n" gfStairLineDefaultStep)
  printf("gfStairLinePlaceByPaste      = %L\n" gfStairLinePlaceByPaste)
  printf("gfInstallStairLineBindKey    = %L\n" gfInstallStairLineBindKey)
  printf("gfStairLineBindKey           = %L\n" gfStairLineBindKey)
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

procedure(gfClearSteinersBBoxFix(@optional (cv gfCurrentLayoutCV()))
  gfClearFlightLinesBBoxFix(cv)
)


/***********************************************************************
 * Create Stair Line (Power FET Tapered Metal Polygon)
 ***********************************************************************/

procedure(gfDeselectAll()
  when(isCallable('geDeselectAllFig) errset(geDeselectAllFig() nil))
  when(isCallable('geDeselectAll) errset(geDeselectAll() nil))
  t
)

procedure(gfSelectObjectSafe(obj)
  let((ok)
    when(obj
      when(isCallable('geSelectObject)
        ok = car(errset(geSelectObject(obj) nil))
      )
      when(!ok && isCallable('geSelectFig)
        ok = car(errset(geSelectFig(obj) nil))
      )
    )
    ok
  )
)

; Power-device metal taper, adapted from the v1 Create Stair Line tool.
; Split cumulative distances in grid ticks. Each diagonal consumes the
; same number of X and Y ticks, including when the division has a remainder.
when(boundp('gfStairLineForm) && gfStairLineForm && isCallable('hiDeleteForm)
  when(hiIsFormDisplayed(gfStairLineForm) hiFormCancel(gfStairLineForm))
  hiDeleteForm(gfStairLineForm))
gfStairLineTargetWin=nil
gfStairLineTargetCV=nil

procedure(gfStairProblem(a b span steps grid)
  cond(
    (!numberp(grid) || grid<=0 "Choose a positive grid.")
    (!integerp(steps) || steps<2 || steps>1000 "Steps must be an integer from 2 to 1000.")
    (!numberp(a) || !numberp(b) || !numberp(span) || a<b || b<=0 || span<=0
      "Require Long side >= Short side > 0 and positive length.")
    (!forall(d list(a b span) gfOnGridP(d grid max(gfOffGridTol 1e-10)))
      "Dimensions must be multiples of the layout grid shown above.")
    (round(b/grid)<1 || round(span/grid)<1 "Sides and length must span at least one grid tick.")
    (a==b nil)
    (round(a/grid)==round(b/grid) "The taper is smaller than one grid tick.")
    (round(a/grid)-round(b/grid)<steps-1
      "Too many steps for this height difference and grid.")
    (round(span/grid)-round(a/grid)+round(b/grid)<steps
      "Increase length. Each horizontal run needs at least one grid step.")
    (t nil))
)

procedure(gfStairPoints(origin a b span steps grid)
  let((problem x0 y0 top drop run x y prevDrop nextDrop pts)
    problem=gfStairProblem(a b span steps grid)
    when(problem error("Create Stair Line: %s\n" problem))
    x0=round(xCoord(origin)/grid)
    y0=round(yCoord(origin)/grid)
    top=y0+round(a/grid)
    drop=round(a/grid)-round(b/grid)
    run=round(span/grid)-drop
    pts=list(list(x0*grid top*grid) list(x0*grid y0*grid))
    prevDrop=0
    when(drop>0
      for(i 1 steps-1
        x=x0+round(float(run)*i/steps)+prevDrop
        y=top-prevDrop
        pts=cons(list(x*grid y*grid) pts)
        nextDrop=round(float(drop)*i/(steps-1))
        pts=cons(list((x+nextDrop-prevDrop)*grid (top-nextDrop)*grid) pts)
        prevDrop=nextDrop))
    x=x0+round(span/grid)
    pts=cons(list(x*grid (top-drop)*grid) pts)
    reverse(cons(list(x*grid y0*grid) pts))
  )
)

procedure(gfStairPlace(cv lpp origin a b span steps grid)
  let((pts fig)
    gfRequireWritable(cv)
    gfCheckGrid(cv grid)
    unless(listp(lpp) && length(lpp)>=2 && stringp(car(lpp)) && stringp(cadr(lpp))
      error("Create Stair Line: invalid layer and purpose.\n"))
    pts=gfStairPoints(origin a b span steps grid)
    fig=dbCreatePolygon(cv list(car(lpp) cadr(lpp)) pts)
    unless(fig error("Create Stair Line: cannot create polygon.\n"))
    when(gfGeometryIssues(fig grid t max(gfOffGridTol 1e-10)) ||
         length(fig~>points)!=length(pts)
      dbDeleteObject(fig)
      error("Create Stair Line: geometry changed on write. Placement reverted.\n"))
    fig)
)

; Retain the v1 non-graphical API and its origin convention.
procedure(gfStairLineRound(val) gfRoundToGrid(val gfSnapGrid))
procedure(gfStairLinePoints(longSide shortSide lineLength stepInput)
  gfStairPoints(0:0 longSide shortSide lineLength stepInput gfSnapGrid))
procedure(gfBuildStairLine(cv lpp longSide shortSide lineLength stepInput)
  gfStairPlace(cv lpp 0:0 longSide shortSide lineLength stepInput gfSnapGrid))

procedure(gfStairLineGetLPP()
  let((val)
    val=gfStairLineForm->LineLayerField->value
    if(!val || val=="Use Current Entry Layer" then
      leGetEntryLayer(techGetTechFile(gfStairLineTargetCV))
    else if(stringp(val) then parseString(val) else val)))
)

procedure(gfStairTargetOK(win cv)
  win && member(win hiGetWindowList('window)) &&
    geGetEditCellView(win)==cv && cv && member(cv~>mode '("a" "w"))
)

; Point entry leaves the clipboard and existing selection untouched.
; The polygon is created only after a point is accepted.
procedure(gfCreateStairLine(@optional (pick gfStairLinePlaceByPaste) seed)
  let((form win cv layer a b span steps grid problem pt result)
    form=gfStairLineForm
    win=gfStairLineTargetWin
    cv=gfStairLineTargetCV
    a=form->LongSideField->value
    b=form->ShortSideField->value
    span=form->LineLengthField->value
    steps=form->StepField->value
    grid=gfSnapGrid
    problem=gfStairProblem(a b span steps grid)
    when(gfStairTargetOK(win cv)
      form->stairTarget->value=sprintf(nil "%s / %s / %s    |    Grid %g"
        cv~>libName cv~>cellName cv~>viewName grid))
    cond(
      (!gfStairTargetOK(win cv)
        form->stairStatus->value="Target changed. Reopen this tool from an editable layout.")
      (problem form->stairStatus->value=problem)
      (t
        hiSetCurrentWindow(win)
        layer=gfStairLineGetLPP()
        if(!listp(layer) || length(layer)!=2 then
          form->stairStatus->value="Select a valid layer and purpose."
        else
          if(pick then
            form->stairStatus->value="Click the lower-left corner in the layout. Esc cancels."
            pt=enterPoint(?prompts list("Stair line: pick lower-left corner or Esc to cancel")
              ?points when(seed list(seed)) ?noInfix t)
            when(pt && gfStairTargetOK(win cv) && hiGetCurrentWindow()==win
              pt=geWindowToEditPoint(win pt))
          else
            pt=list(form->stairX->value form->stairY->value))
          cond(
            (!pt form->stairStatus->value="Cancelled. No polygon created.")
            (!gfStairTargetOK(win cv) || hiGetCurrentWindow()!=win || win!=gfStairLineTargetWin ||
              cv!=gfStairLineTargetCV || !hiIsFormDisplayed(form)
              form->stairStatus->value="Target changed. Placement cancelled.")
            (t
              result=car(errset(gfStairPlace(cv layer pt a b span steps grid) t))
              form->stairStatus->value=if(result then
                sprintf(nil "Placed %d run(s) on %s %s at %L." if(a==b then 1 else steps) car(layer) cadr(layer) car(result~>bBox))
                else "Placement failed. Check the layer, grid and CIW."))))))
    result)
)

procedure(gfStairLineGUI()
  let((cv win tech fields layer longVal shortVal lenVal stepVal)
    cv=gfRequireWritable(gfCurrentLayoutCV())
    gfCheckGrid(cv gfSnapGrid)
    win=hiGetCurrentWindow()
    tech=techGetTechFile(cv)
    longVal=gfStairLineDefaultLongSide
    shortVal=gfStairLineDefaultShortSide
    lenVal=gfStairLineDefaultLineLength
    stepVal=gfStairLineDefaultStep
    when(boundp('gfStairLineForm) && gfStairLineForm &&
         (cv!=gfStairLineTargetCV || win!=gfStairLineFormWin || tech!=gfStairLineFormTech)
      longVal=gfStairLineForm->LongSideField->value
      shortVal=gfStairLineForm->ShortSideField->value
      lenVal=gfStairLineForm->LineLengthField->value
      stepVal=gfStairLineForm->StepField->value
      when(hiIsFormDisplayed(gfStairLineForm) hiFormCancel(gfStairLineForm))
      hiDeleteForm(gfStairLineForm))
    gfStairLineTargetCV=cv
    gfStairLineTargetWin=win
    unless(boundp('gfStairLineForm) && gfStairLineForm
      gfStairLineFormTech=tech
      gfStairLineFormWin=win
      layer=leCreateLayerField('LineLayerField ?techFile tech ?maxVisibleItems 20
        ?prependChoices list("Use Current Entry Layer") ?value "Use Current Entry Layer")
      fields=hiCreateVerticalBoxLayout('stairRoot ?spacing 6 ?items list(
        gfProbeOutput('stairTarget)
        hiCreateHorizontalBoxLayout('stairLayer ?items list(
          hiCreateLabel(?name 'layerTitle ?labelText "Layer / purpose") list(layer 'stretch 1)))
        hiCreateFormLayout('stairProfile ?frame "Power device taper" ?items list(
          hiCreateFloatField(?name 'LongSideField ?prompt "Long side (left)" ?value longVal)
          hiCreateFloatField(?name 'ShortSideField ?prompt "Short side (right)" ?value shortVal)
          hiCreateFloatField(?name 'LineLengthField ?prompt "Line length" ?value lenVal)
          hiCreateIntField(?name 'StepField ?prompt "Steps (horizontal runs)" ?value stepVal ?range '(2 1000))))
        hiCreateHorizontalBoxLayout('coords ?frame "Lower-left corner in edit coordinates" ?items list(
          hiCreateFloatField(?name 'stairX ?prompt "X" ?value 0.0)
          hiCreateFloatField(?name 'stairY ?prompt "Y" ?value 0.0)))
        gfProbeOutput('stairStatus)
        hiCreateHorizontalBoxLayout('placeButtons ?items list(
          gfProbeButton('stairPick "Pick in layout" "gfCreateStairLine(t)")
          gfProbeButton('stairPlace "Place at X/Y" "gfCreateStairLine(nil)")
          gfProbeButton('stairClose "Close" "hiFormCancel(gfStairLineForm)")))))
      hiCreateLayoutForm('gfStairLineForm "goldFishToolkit  |  Create Stair Line" fields
        ?dialogStyle 'modeless ?buttonLayout 'Empty ?initialSize list(480 355)))
    gfStairLineForm->stairTarget->value=sprintf(nil "%s / %s / %s    |    Grid %g"
      cv~>libName cv~>cellName cv~>viewName gfSnapGrid)
    gfStairLineForm->stairStatus->value="45-degree transitions. Choose a layer and a placement method."
    hiDisplayForm(gfStairLineForm))
)

; Backward-compatible aliases.
procedure(StairLineGUI()
  gfStairLineGUI()
)

procedure(CreateStairLine()
  gfCreateStairLine()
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


procedure(gfCBStairLine()
  errset(gfStairLineGUI() t)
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
when(isCallable('gfLiveStop) gfLiveStop())
when(boundp('gfTracePanel) && gfTracePanel && hiIsFormDisplayed(gfTracePanel)
  hiFormCancel(gfTracePanel))
procedure(gfEnsureSlash(dir)
  if(stringp(dir) && dir != "" && substring(dir strlen(dir) 1) != "/" then
    strcat(dir "/")
  else
    dir
  )
)

procedure(gfTrimPath(s)
  let((start stop ch)
    if(!stringp(s) then "" else
      start = 1
      stop = strlen(s)
      while(start <= stop && member(substring(s start 1) '(" " "\t" "\r" "\n"))
        start = start + 1
      )
      while(stop >= start && member(substring(s stop 1) '(" " "\t" "\r" "\n"))
        stop = stop - 1
      )
      if(start > stop then "" else substring(s start stop - start + 1))
    )
  )
)

gfToolkitDir = let((raw src slash)
  raw = car(errset(get_filename(piport) nil))
  src = when(stringp(raw) && raw != "" && !index(raw "*") simplifyFilename(raw))
  slash = when(src rindex(src "/"))
  if(slash then
    substring(src 1 strlen(src) - strlen(slash) + 1)
  else
    ""
  )
)

procedure(gfResolveHelper()
  let((candidates found dir candidate)
    candidates = list(
      gfToolkitDir
      simplifyFilename("./")
      simplifyFilename("~/goldFishToolkit")
      simplifyFilename("~/Desktop/goldFishToolkit")
      simplifyFilename("~/Desktop/skill_tools")
      simplifyFilename("~/skill_tools")
    )
    foreach(raw candidates
      when(!found && stringp(raw) && raw != ""
        dir = gfEnsureSlash(raw)
        candidate = strcat(dir "gfParasitics.py")
        when(isFile(candidate)
          gfToolkitDir = dir
          found = candidate
        )
      )
    )
    found || strcat(gfEnsureSlash(gfToolkitDir) "gfParasitics.py")
  )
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
  let((tool cleanPath src tmp errTmp status port errPort errLine line rows fields done failed)
    tool=gfResolveHelper()
    cleanPath=gfTrimPath(path)
    src=if(cleanPath != "" then simplifyFilename(cleanPath) else "")
    unless(member(mode '("dspf" "stack"))
      gfImportMessage=sprintf(nil "Unsupported import mode %L." mode)
      error("goldFishToolkit: %s\n" gfImportMessage))
    unless(isFile(tool)
      gfImportMessage=sprintf(nil "Missing Python helper gfParasitics.py (checked %s)." tool)
      error("goldFishToolkit: %s\n" gfImportMessage))
    unless(src != "" && isFile(src)
      gfImportMessage=sprintf(nil "File not found: %s" if(src != "" then src else "<empty path>"))
      error("goldFishToolkit: %s\n" gfImportMessage))
    when(index(src "'") || index(tool "'") || index(src "\n") || index(tool "\n")
      gfImportMessage="Unsupported single quote or newline in file path."
      error("goldFishToolkit: %s\n" gfImportMessage))
    tmp=makeTempFileName("/tmp/gfImport")
    errTmp=strcat(tmp ".err")
    unwindProtect(
      progn(
        status=system(sprintf(nil "/usr/bin/env -u LD_LIBRARY_PATH -u LD_PRELOAD /usr/bin/python3 -I '%s' %s '%s' '%s' 2>'%s'" tool mode src tmp errTmp))
        unless(isFile(tmp)
          when(isFile(errTmp)
            errPort=infile(errTmp)
            when(errPort
              while(gets(line errPort)
                when(gfTrimPath(line) != "" errLine=gfTrimPath(line))
              )
              close(errPort)
              errPort=nil
            )
          )
          gfImportMessage=if(errLine then
            sprintf(nil "Python helper error: %s" errLine)
          else
            sprintf(nil "Python helper did not produce output (status=%L). Check /usr/bin/python3." status)
          )
          error("goldFishToolkit: %s\n" gfImportMessage))
        port=infile(tmp)
        while(gets(line port)
          fields=parseString(line "\t\r\n")
          case(car(fields)
            ("ERROR"
              failed=t
              gfImportMessage=cadr(fields)
              error("goldFishToolkit: %s\n" cadr(fields)))
            ("DONE" done=t)
            (t rows=cons(fields rows))
          )
        )
      )
      progn(
        when(port close(port))
        when(errPort close(errPort))
        when(isFile(tmp) deleteFile(tmp))
        when(isFile(errTmp) deleteFile(errTmp))
      )
    )
    unless(!failed && status != 1 && done && rows
      gfImportMessage=sprintf(nil "Incomplete import from Python helper (status=%L)." status)
      error("goldFishToolkit: %s\n" gfImportMessage))
    reverse(rows)
  )
)

procedure(gfOptionalNum(s)
  when(s && s!="-" atof(s))
)

procedure(gfLoadLayerStack(path)
  let((rows layers data)
    when(gfLiveWin gfLiveStop())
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
    gfStackFile=simplifyFilename(gfTrimPath(path))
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
    gfPexFile=simplifyFilename(gfTrimPath(path))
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
  let((had)
    gfProbeErase()
    gfTraceClean()
    foreach(key gfPexOverlays
      when(gfPexOverlays[key]
        had=t
        errset(geDeleteHilightSet(gfPexOverlays[key]) nil))
    )
    gfPexOverlays=makeTable('gfOverlays nil)
    when(had && isCallable('geRefresh) geRefresh())
    t
  )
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

; A DSPF hierarchy path is data, not a legal local OA net name.
; Index each visited cellview once per operation. Never retain OA IDs
; across edits, and never search a parent for an unresolved leaf.
procedure(gfPexCache()
  list(makeTable('gfLocalNets nil) makeTable('gfLocalInsts nil))
)

procedure(gfPexParts(name)
  let((parts)
    when(stringp(name) && name!=""
      parts=parseString(name "/")
      when(parts && buildString(parts "/")==name parts)))
)

procedure(gfPexLocal(cv name cache instP @optional (fold t))
  let((byView idx key hits exact)
    when(cv && stringp(name) && name!="" && !index(name "/")
      byView=if(instP then cadr(cache) else car(cache))
      idx=byView[cv]
      unless(idx
        idx=makeTable('gfLocalIndex nil)
        foreach(obj if(instP then cv~>instances else cv~>nets)
          when(obj~>name
            key=upperCase(obj~>name)
            idx[key]=cons(obj idx[key])
            ; A schematic array member shares its symbol's child schematic.
            when(instP && cv~>cellViewType=="schematic" &&
                 index(obj~>name "<") && index(obj~>name ":")
              foreach(bit car(errset(dbProduceMemName(obj~>name) nil))
                key=upperCase(bit)
                unless(member(obj idx[key]) idx[key]=cons(obj idx[key]))))))
        byView[cv]=idx)
      hits=idx[upperCase(name)]
      exact=setof(obj hits obj~>name==name)
      cond((exact && !cdr(exact) car(exact))
           (fold && hits && !cdr(hits) car(hits)))))
)

procedure(gfPexInstance(cv part cache)
  let((inst)
    inst=gfPexLocal(cv part cache t)
    ; SPICE subcircuit prefix XI3 commonly corresponds to OA instance I3.
    ; Never strip a prefix when the original spelling is ambiguous.
    when(!inst && strlen(part)>1 && upperCase(substring(part 1 1))=="X" &&
         !cadr(cache)[cv][upperCase(part)]
      inst=gfPexLocal(cv substring(part 2) cache t))
    when(inst && inst~>objType=="inst" inst))
)

; Return the net, a geAddHilightFig hierarchy path and the leaf-to-top
; transform used for labels and zoom. A symbol has no internal wires.
procedure(gfPexHit(cv name cache)
  let((parts level inst path xf net)
    parts=gfPexParts(name)
    level=cv
    while(level && cdr(parts)
      inst=when(level~>cellViewType=="maskLayout" gfPexInstance(level car(parts) cache))
      level=when(inst inst~>master)
      when(level && level~>cellViewType!="maskLayout" level=nil)
      when(level
        path=cons(list(inst 0 0 0) path)
        xf=if(xf then dbConcatTransform(inst~>transform xf) else inst~>transform))
      parts=cdr(parts))
    when(level && parts
      net=gfPexLocal(level car(parts) cache nil)
      when(net list(net reverse(path) xf))))
)

procedure(gfPexFigs(hit)
  when(hit setof(f car(hit)~>figs f~>bBox && !member(f~>objType '("label" "textDisplay"))))
)
procedure(gfPexBox(hit fig)
  if(caddr(hit) then dbTransformBBox(fig~>bBox caddr(hit)) else fig~>bBox)
)
procedure(gfPexMark(hl hit fig)
  if(cadr(hit) then geAddHilightFig(hl fig nil cadr(hit)) else geAddHilightFig(hl fig nil))
)

; Resolve a schematic only on explicit request. Release every read
; reference and return strings so the caller can open the final view.
procedure(gfPexChildSpec(root name)
  let((parts cv inst refs spec net cache)
    parts=gfPexParts(name)
    cache=gfPexCache()
    when(root && root~>cellViewType=="schematic" && cdr(parts)
      cv=root
      unwindProtect(
        progn(
          while(cv && cdr(parts)
            inst=gfPexInstance(cv car(parts) cache)
            cv=when(inst && ddGetObj(inst~>libName inst~>cellName "schematic")
              dbOpenCellViewByType(inst~>libName inst~>cellName "schematic" "schematic" "r"))
            when(cv refs=cons(cv refs))
            parts=cdr(parts))
          when(cv
            net=gfPexLocal(cv car(parts) cache nil)
            when(net spec=list(cv~>libName cv~>cellName net~>name))))
        foreach(ref refs dbClose(ref))))
    spec)
)

procedure(gfPexShow(cv filter)
  let((layout hl name hit cache figs pt pt2 label height (shown 0) (missing 0) (limited 0) (child 0) xy)
    cache=gfPexCache()
    layout=cv~>cellViewType=="maskLayout"
    height=if(layout then gfPexLabelHeight else gfSchLabelHeight)
    hl=gfOverlay(cv)
    foreach(row gfPexRows
      when(!filter || filter=="" || filter==cadr(row)
        name=gfPexName(cadr(row) cv~>cellViewType)
        hit=gfPexHit(cv name cache)
        figs=gfPexFigs(hit)
        xy=layout && gfPexUseXY && nth(9 row)!="-"
        when(xy && cv~>bBox
          xy=xCoord(car(cv~>bBox))<=atof(nth(9 row)) && xCoord(cadr(cv~>bBox))>=atof(nth(9 row)) &&
             yCoord(car(cv~>bBox))<=atof(nth(10 row)) && yCoord(cadr(cv~>bBox))>=atof(nth(10 row)))
        pt=cond(
          (xy list(atof(nth(9 row)) atof(nth(10 row))))
          (figs centerBox(gfPexBox(hit car(figs))))
        )
        pt2=when(xy && nth(11 row)!="-" list(atof(nth(11 row)) atof(nth(12 row))))
        cond(
          (!layout && cdr(gfPexParts(name)) child=child+1)
          (!pt
            missing=missing+1
            when(gfVerbose || (filter && filter!="") printf("DSPF: no anchor for %s -> %L in %s.\n" cadr(row) name cv~>viewName))
          )
          (shown>=gfPexMaxLabels limited=limited+1)
          (t
            label=sprintf(nil "%s C=%.4gfF Rmax=%s" cadr(row) atof(caddr(row))
              if(nth(5 row)=="-" then "N/A" else sprintf(nil "%.4gohm" atof(nth(5 row)))))
            when(pt2 && !equal(pt pt2) && gfProbeInside(pt2 cv~>bBox) geAddHilightLine(hl list(pt pt2)))
            when(filter && filter!="" foreach(f figs gfPexMark(hl hit f)))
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
    when(child>0 printf("DSPF: %d child paths outside top schematic. Use Net Inspector > Inspect net > Open child.\n" child))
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
gfProbeChild=nil
gfProbeSide=nil
gfProbeLib=nil
gfProbeCell=nil
gfProbeBox=nil
gfProbeWin=nil
gfProbeBusy=nil
gfProbeManual=nil
gfProbePeer=nil

when(boundp('gfRevForm) && gfRevForm && isCallable('hiIsFormDisplayed) && hiIsFormDisplayed(gfRevForm)
  hiFormCancel(gfRevForm))
; Reverse lookup uses all extracted coordinates. Display samples are separate.
; A 10-um tile narrows the exact point-in-contour test. Use only occupied
; rows for very large boxes so query time is bounded by the data size.
gfRevForm=nil
gfRevSource=nil
gfRevPending=nil
gfRevTiles=makeTable('gfRevTiles nil)
gfRevCount=0
procedure(gfRevInsert(name layer pt)
  let((i j col)
    i=floor(xCoord(pt)/10.0)
    j=floor(yCoord(pt)/10.0)
    col=gfRevTiles[i]
    unless(col col=makeTable('gfRevCol nil) gfRevTiles[i]=col)
    col[j]=cons(list(name layer pt) col[j])
    gfRevCount=gfRevCount+1)
)
procedure(gfRevRegion(box)
  let((i0 i1 j0 j1 buckets col)
    i0=floor(xCoord(car(box))/10.0)
    j0=floor(yCoord(car(box))/10.0)
    i1=floor(xCoord(cadr(box))/10.0)
    j1=floor(yCoord(cadr(box))/10.0)
    if((1.0+i1-i0)*(1.0+j1-j0)<4096 then
      for(i i0 i1
        col=gfRevTiles[i]
        when(col for(j j0 j1 when(col[j] buckets=cons(col[j] buckets)))))
    else
      foreach(i gfRevTiles
        when(i>=i0 && i<=i1
          col=gfRevTiles[i]
          foreach(j col when(j>=j0 && j<=j1 buckets=cons(col[j] buckets))))))
    buckets)
)
procedure(gfRevContour(f)
  let((a b)
    case(f~>objType
      ("rect"
        a=car(f~>bBox)
        b=cadr(f~>bBox)
        list(a list(xCoord(b) yCoord(a)) b list(xCoord(a) yCoord(b))))
      ("polygon" f~>points)
      (("path" "pathSeg") gfPathOutline(f)))))
; Closed-boundary even-odd containment, including horizontal and 45-degree edges.
procedure(gfRevContains(pt poly)
  prog((prev x y inside)
    unless(pt && length(poly)>=3 return(nil))
    x=xCoord(pt)
    y=yCoord(pt)
    prev=car(last(poly))
    foreach(p poly
      when(x>=min(xCoord(prev) xCoord(p)) && x<=max(xCoord(prev) xCoord(p)) &&
           y>=min(yCoord(prev) yCoord(p)) && y<=max(yCoord(prev) yCoord(p)) &&
           abs(gfTurn(prev p pt))<1e-10 return(t))
      when((yCoord(prev)>y)!=(yCoord(p)>y) &&
        x<xCoord(prev)+(y-yCoord(prev))*float(xCoord(p)-xCoord(prev))/(yCoord(p)-yCoord(prev))
        inside=!inside)
      prev=p)
    return(inside))
)
procedure(gfRevTouch(a b)
  prog((prevA prevB)
    unless(a && b return(nil))
    when(gfRevContains(car(a) b) || gfRevContains(car(b) a) return(t))
    prevA=car(last(a))
    foreach(p a
      prevB=car(last(b))
      foreach(q b
        when(gfCrossing(prevA p prevB q) return(t))
        prevB=q)
      prevA=p)
    return(nil))
)
procedure(gfRevLayers(via)
  let((vd a b)
    when(member(via~>objType '("stdVia" "customVia"))
      vd=via~>viaHeader~>viaDef
      a=vd~>layer1~>name
      b=vd~>layer2~>name
      when(a && b list(a b))))
)
procedure(gfRevOnLayer(f layer)
  f~>layerName==layer && member(f~>objType '("rect" "polygon" "path" "pathSeg")) &&
    member(f~>purpose '("drawing" "pin"))
)
; Evidence counters contain only DSPF names that can be inspected.
procedure(gfRevCountName(counts name)
  when(stringp(name) && name!=""
    let((matches folded)
      matches=gfProbeResolve(name "maskLayout")
      unless(matches
        folded=gfProbeFold[upperCase(name)]
        unless(cdr(folded) || assoc(car(folded) gfPexMap) matches=folded))
      foreach(n matches counts[n]=1)))
)
procedure(gfRevRows(counts source)
  let((rows)
    foreach(n counts when(counts[n] rows=cons(list(n source counts[n]) rows)))
    sort(rows lambda((a b) if(caddr(a)==caddr(b) then alphalessp(car(a) car(b))
      else caddr(a)>caddr(b)))))
)
; A point covered by conductors on different layers is a projection,
; not evidence of a short. Require a choice if every hit is shared.
procedure(gfRevShared(cv pt layer)
  let((box)
    box=list(pt pt)
    exists(o dbGetOverlaps(cv box t 0)
      o~>layerName && o~>layerName!=layer && gfRevOnLayer(o o~>layerName) &&
      gfRevContains(pt gfRevContour(o))))
)
procedure(gfRevCoords(f poly tagged plain clearHits)
  let((box name layer pt)
    box=f~>bBox
    foreach(bucket gfRevRegion(box)
      foreach(rec bucket
        layer=cadr(rec)
        pt=caddr(rec)
        when((layer=="-" || layer==f~>layerName) && gfProbeInside(pt box) && gfRevContains(pt poly)
          name=car(rec)
          if(layer=="-" then
            plain[name]=(plain[name] || 0)+1
            unless(clearHits[name] || gfRevShared(f~>cellView pt f~>layerName)
              clearHits[name]=t)
            else tagged[name]=(tagged[name] || 0)+1)))))
)
procedure(gfRevPlainHits(plain clearHits connected)
  let((rows)
    rows=gfRevRows(plain if(connected then "Connected XY only" else "XY only"))
    if(rows && !cdr(rows) && !clearHits[caar(rows)] then
      list(list(caar(rows) "XY overlap" caddar(rows)))
    else rows))
)
procedure(gfRevLabels(f poly near counts)
  let((txt)
    gfRevCountName(counts f~>pin~>term~>name)
    foreach(o near
      when(o~>layerName==f~>layerName
        cond(
          (o~>objType=="label" && gfRevContains(o~>xy poly)
            txt=o~>theLabel
            gfRevCountName(counts txt))
          (o!=f && gfRevOnLayer(o f~>layerName) && o~>pin &&
            gfRevTouch(poly gfRevContour(o))
            gfRevCountName(counts o~>pin~>term~>name)
            gfRevCountName(counts o~>net~>name))))))
)
; Follow actual same-layer touches, or an OA via whose origin is
; inside each conductor and whose technology definition names both layers.
; Stop rather than auto-pick if a large mesh has not been fully examined.
procedure(gfRevWalk(cv seed)
  prog((queue seen f poly near layer layers localPoly viaPt
        size work names tagged plain neighbors clearHits)
    size=1
    work=0
    seen=makeTable('gfSeen nil)
    names=makeTable('gfConnectedNames nil)
    tagged=makeTable('gfConnectedTagged nil)
    clearHits=makeTable('gfUniqueConnected nil)
    plain=makeTable('gfConnectedPlain nil)
    seen[seed]=t
    if(gfRevLayers(seed) then
      layers=gfRevLayers(seed)
      viaPt=seed~>origin
      foreach(o dbGetOverlaps(cv seed~>bBox t 0)
        when(member(o~>layerName layers) && gfRevOnLayer(o o~>layerName) &&
             gfRevContains(viaPt gfRevContour(o))
          seen[o]=t
          size=size+1
          when(size>128 return('limit))
          queue=cons(o queue)))
    else queue=list(seed))
    while(queue
      f=car(queue)
      queue=cdr(queue)
      layer=f~>layerName
      poly=gfRevContour(f)
      near=dbGetOverlaps(cv f~>bBox t 0)
      work=work+length(near)
      when(work>4096 || length(poly)>512 return('limit))
      when(f!=seed
        gfRevCountName(names f~>net~>name)
        gfRevLabels(f poly near names)
        gfRevCoords(f poly tagged plain clearHits))
      neighbors=nil
      foreach(o near
        unless(seen[o]
          cond(
            (gfRevOnLayer(o layer)
              localPoly=gfRevContour(o)
              when(length(localPoly)>512 return('limit))
              when(gfRevTouch(poly localPoly) neighbors=cons(o neighbors)))
            (member(o~>objType '("stdVia" "customVia"))
              layers=gfRevLayers(o)
              viaPt=o~>origin
              when(member(layer layers) && gfRevContains(viaPt poly)
                seen[o]=t
                gfRevCountName(names o~>net~>name)
                foreach(other dbGetOverlaps(cv o~>bBox t 0)
                  when(!seen[other] && member(other~>layerName layers) &&
                       gfRevOnLayer(other other~>layerName) && gfRevContains(viaPt gfRevContour(other))
                    neighbors=cons(other neighbors))))))))
      foreach(o neighbors
        unless(seen[o]
          seen[o]=t
          size=size+1
          when(size>128 return('limit))
          queue=cons(o queue))))
    return(gfRevRows(names "Connected pin/net") || gfRevRows(tagged "Connected XY + layer") ||
           gfRevPlainHits(plain clearHits t)))
)
procedure(gfRevLookup(cv f trace)
  let((poly labels tagged plain rows clearHits)
    poly=gfRevContour(f)
    when(trace && f~>cellView==cv && gfRevLayers(f) rows=gfRevWalk(cv f))
    when(poly && f~>cellView==cv
      labels=makeTable('gfLocalLabels nil)
      tagged=makeTable('gfTaggedHits nil)
      clearHits=makeTable('gfUniqueDirect nil)
      plain=makeTable('gfPlainHits nil)
      gfRevLabels(f poly dbGetOverlaps(cv f~>bBox list(f~>layerName) 0) labels)
      rows=gfRevRows(labels "Pin / label")
      unless(rows
        gfRevCoords(f poly tagged plain clearHits)
        rows=gfRevRows(tagged "XY + layer") || gfRevPlainHits(plain clearHits nil))
      when(!rows && trace && gfRevOnLayer(f f~>layerName) rows=gfRevWalk(cv f)))
    rows)
)
procedure(gfRevDismiss()
  gfRevPending=nil
  when(gfRevForm && hiIsFormDisplayed(gfRevForm) hiFormCancel(gfRevForm))
)
procedure(gfRevPick()
  let((idx row snap)
    idx=car(gfRevForm->revChoices->value)
    snap=gfProbeSnapshot(gfProbeViews() "maskLayout")
    when(integerp(idx) && gfRevPending
      row=nth(idx car(gfRevPending))
      if(!equal(snap cadr(gfRevPending)) || !row || !gfProbeRows[car(row)] then
        gfRevDismiss()
        gfProbeEmpty("Selection changed. Click Read layout to refresh.")
      else
        gfRevDismiss()
        gfRevSource=list(car(row) strcat("Chosen " cadr(row)) car(cadr(snap)))
        gfProbeShow(car(row) gfProbeViews()))))
)
procedure(gfRevCandidates(rows snap)
  let((fields)
    unless(gfRevForm
      fields=hiCreateVerticalBoxLayout('revRoot ?spacing 5 ?items list(
        hiCreateLabel(?name 'revHint ?labelText "Select a candidate to inspect. XY alone cannot prove connectivity.")
        list(hiCreateReportField(?name 'revChoices ?selectMode 'single ?choices nil
          ?headers '(("DSPF net" 233 left string nil) ("Evidence" 165 left string nil)
                     ("Hits" 65 right string nil) ("C (fF)" 88 right string nil))) 'stretch 1)
        hiCreateHorizontalBoxLayout('revActions ?items list(
          gfProbeButton('revUse "Inspect candidate" "gfRevPick()")
          gfProbeButton('revCancel "Cancel" "gfRevDismiss()")))))
      hiCreateLayoutForm('gfRevForm "goldFishToolkit  |  Net candidates" fields
        ?initialSize list(615 310) ?buttonLayout 'Empty ?dialogStyle 'modeless))
    gfRevPending=list(rows snap)
    gfRevForm->revChoices->choices=foreach(mapcar row rows
      list(car(row) cadr(row) sprintf(nil "%d" caddr(row)) caddr(gfProbeRows[car(row)])))
    hiDisplayForm(gfRevForm))
)
procedure(gfRevInspect(views snap)
  let((cv f rows)
    cv=cadr(car(setof(v views caddr(v)=="maskLayout")))
    f=car(cadr(snap))
    cond(
      (cdr(cadr(snap)) gfProbeEmpty("Select one unassigned shape at a time for reverse lookup."))
      (!gfRevContour(f) && !gfRevLayers(f) gfProbeEmpty("Select a rectangle, polygon, path, path segment or via."))
      (gfRevLayers(f) && !gfProbePanel->traceNear->value gfProbeEmpty("Enable Trace metal + vias to inspect a via."))
      (t
        rows=gfRevLookup(cv f gfProbePanel->traceNear->value)
        cond(
          (rows=='limit gfProbeEmpty("Trace limit reached. Pick a smaller section or use Inspect net."))
          (!rows gfProbeEmpty("No OA net or matching DSPF point. Check coordinates, labels or Inspect net."))
          (cdr(rows) || cadar(rows)=="XY overlap"
            gfProbeEmpty(if(cdr(rows) then sprintf(nil "%d candidates. Choose a net or click Read layout to retry." length(rows))
              else "XY overlaps multiple layers. Confirm the candidate or cancel."))
            gfRevCandidates(rows snap))
          (t
            gfRevSource=list(caar(rows) cadar(rows) f)
            gfProbeShow(caar(rows) views))))))
)

procedure(gfProbeResetData()
  gfRevDismiss()
  gfRevTiles=makeTable('gfRevTiles nil)
  gfRevCount=0
  gfRevSource=nil
  gfProbeFold=makeTable('gfProbeFold nil)
  gfProbeChild=nil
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
          gfProbeFold[upperCase(name)]=cons(name gfProbeFold[upperCase(name)])
          names=cons(rec names))
        ("P"
          unless(length(rec)==5 error("Invalid coupling record.\n"))
          gfProbePairs[name]=cons(cddr(rec) gfProbePairs[name]))
        ("K"
          data=cdddr(rec)
          while(cdr(data)
            gfRevInsert(name caddr(rec) list(atof(car(data)) atof(cadr(data))))
            data=cddr(data)))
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
  let((had)
    when(gfProbeMarks
      had=t
      foreach(mark gfProbeMarks errset(geDeleteHilightSet(mark) nil))
    )
    gfProbeMarks=nil
    gfProbeBox=nil
    gfProbeWin=nil
    when(had && isCallable('geRefresh) geRefresh())
    t
  )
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

; Existing sessions may already have a loaded DSPF on script reload.
gfProbeFold=makeTable('gfProbeFold nil)
foreach(row gfPexRows
  gfProbeFold[upperCase(cadr(row))]=cons(cadr(row) gfProbeFold[upperCase(cadr(row))]))

; Explicit mappings and exact names take priority. Only fold case if
; the round trip also selects the original OA net in the source view.
procedure(gfProbeResolve(oaName @optional (viewType "schematic") cv)
  let((names folded hit)
    when(gfProbeRows[oaName] && gfPexName(oaName viewType)==oaName
      names=list(oaName))
    foreach(entry gfPexMap
      when(if(viewType=="schematic" then caddr(entry) else cadr(entry))==oaName &&
           gfProbeRows[car(entry)] && !member(car(entry) names)
        names=cons(car(entry) names)))
    when(!names && cv && !gfProbeRows[oaName]
      folded=gfProbeFold[upperCase(oaName)]
      when(folded && !cdr(folded) && !assoc(car(folded) gfPexMap)
        hit=gfPexHit(cv car(folded) gfPexCache())
        when(hit && car(hit)~>name==oaName names=folded)))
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
procedure(gfProbeDraw(view name peerP @optional localName)
  let((win cv layout mapped hit box figs hl row anchor text ht pts anchorBox bounds (count 0) (dots 0))
    win=car(view)
    cv=cadr(view)
    layout=caddr(view)=="maskLayout"
    row=gfProbeRows[name]
    mapped=localName || gfPexName(name cv~>cellViewType)
    hit=gfPexHit(cv mapped gfPexCache())
    figs=gfPexFigs(hit)
    hl=geCreateHilightSet(cv list(if(peerP then "y3" else "y0") "drawing") nil)
    unless(hl error("Cannot create net highlight.\n"))
    gfProbeMarks=cons(hl gfProbeMarks)
    foreach(f figs
      when(car(errset(gfPexMark(hl hit f) nil))
        box=gfPexBox(hit f)
        count=count+1
        unless(anchor
          anchorBox=box
          anchor=centerBox(anchorBox))
        when(layout gfProbeExtend(win box))
      )
    )
    when(layout && !peerP && gfRevSource && car(gfRevSource)==name &&
         member(caddr(gfRevSource) geGetSelSet(win))
      box=caddr(gfRevSource)~>bBox
      gfProbeExtend(win box)
      unless(anchor
        anchorBox=box
        anchor=centerBox(box))
      unless(member(caddr(gfRevSource) figs)
        geAddHilightFig(hl caddr(gfRevSource) nil)))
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
  let((form (nf 0) (nd 0) (ns 0) (np 0) (sp 0) (dp 0) childWin childCount hasSch hasLayout result)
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
    when(gfProbeChild && car(gfProbeChild)==gfProbeCurrent
      childWin=cadr(gfProbeChild)
      if(member(childWin hiGetWindowList('window)) && geGetEditCellView(childWin)==caddr(gfProbeChild) then
        childCount=car(gfProbeDraw(list(childWin caddr(gfProbeChild) "schematic")
          gfProbeCurrent nil nth(3 gfProbeChild)))
      else gfProbeChild=nil))
    geRefresh()
    form->notice->value=strcat(
      cond((!hasLayout "Open layout")
           (nf>0 sprintf(nil "Layout: %d" nf))
           (nd>0 sprintf(nil "Layout: DSPF points only (%d)" nd))
           (gfRevSource "Selected shape")
           (t "No layout shapes"))
      "   |   "
      cond((!hasSch "Open schematic")
           (ns>0 sprintf(nil "Schematic: %d" ns))
           (childCount sprintf(nil "Child %s: %d wires" nth(3 gfProbeChild) childCount))
           (cdr(gfPexParts(gfPexName(gfProbeCurrent "schematic"))) "Child net: use Open child")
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
    gfRevDismiss()
    gfRevSource=nil
    gfProbeErase()
    gfProbeCurrent=nil
    gfProbeChild=nil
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
    gfRevDismiss()
    unless(gfProbeCurrent==name gfProbeChild=nil)
    when(gfRevSource && car(gfRevSource)!=name gfRevSource=nil)
    gfProbeCurrent=name
    gfProbePeer=nil
    form->activeName->value=strcat(
      cond((gfProbeManual "DSPF") (gfRevSource cadr(gfRevSource)) (gfProbeSide=="maskLayout" "Layout") (t "Schematic"))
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
      unless(refreshOnly gfRevSource=nil gfRevDismiss())
      cond(
        (gfProbeInvalid gfProbeEmpty(gfProbeInvalid))
        (gfPexDesign && gfPexDesign!=gfProbeCell
          gfProbeEmpty(sprintf(nil "DSPF top %s does not match %s." gfPexDesign gfProbeCell)))
        (refreshOnly
          when(gfProbeCurrent && !equal(views oldViews) gfProbeRender(views)))
        (gfProbeManual gfProbeShow(gfProbeManual views))
        (!snapshot gfProbeEmpty("Select one connected shape in layout or a wire in schematic."))
        (!names && gfProbeSide=="maskLayout" && form->inferXY->value && gfPexRows
          gfRevInspect(views snapshot))
        (!names gfProbeEmpty("No OA net on this selection. Pick a connected shape or use Inspect net."))
        (cdr(names) gfProbeEmpty("Multiple nets selected. Select just one net."))
        (t
          resolved=gfProbeResolve(car(names) gfProbeSide
            cadr(car(setof(v views caddr(v)==gfProbeSide))))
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

procedure(gfProbeOpenChild()
  let((name root path spec cv win)
    name=gfProbeCurrent
    path=when(name gfPexName(name "schematic"))
    root=cadr(car(setof(v gfProbeViews() caddr(v)=="schematic")))
    cond(
      (!name gfProbePanel->notice->value="Inspect a hierarchical DSPF net first.")
      (!cdr(gfPexParts(path)) gfProbePanel->notice->value="This net has no child path. Use Open schematic.")
      (!root gfProbePanel->notice->value="Open the top schematic first, then click Open child.")
      (t
        spec=gfPexChildSpec(root path)
        when(spec
          foreach(w remove(hiGetCIWindow() hiGetWindowList('window))
            cv=car(errset(geGetEditCellView(w) nil))
            when(cv && cv~>libName==car(spec) && cv~>cellName==cadr(spec) &&
                 cv~>viewName=="schematic" && cv~>cellViewType=="schematic" win=w))
          unless(win win=deOpenCellView(car(spec) cadr(spec) "schematic" "schematic" nil "r")))
        if(win then
          cv=geGetEditCellView(win)
          gfProbeChild=list(name win cv caddr(spec))
          hiRaiseWindow(win)
          gfProbeRender(gfProbeViews())
          hiRegTimer(sprintf(nil "gfProbeFront(%d)" gfProbeEpoch) 5)
        else
          gfProbePanel->notice->value="Child path or wire not found. Check Map names and the schematic view.")))
    win)
)

procedure(gfProbeSyncFile()
  let((form)
    form=gfProbePanel
    form->xySummary->value=sprintf(nil "%d indexed DSPF points" gfRevCount)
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
      gfProbeButton('childBtn "Open child" "gfProbeOpenChild()")
      gfProbeButton('traceBtn "Trace estimator..." "gfTracePanelOpen()")
      gfProbeButton('clearBtn "Clear highlights" "gfProbeClear()")
      gfProbeButton('closeBtn "Close" "hiFormCancel(gfProbePanel)")))
    hiCreateVerticalBoxLayout('root ?spacing 7 ?items list(source tools
      hiCreateHorizontalBoxLayout('reverseTools ?items list(
        hiCreateBooleanButton(?name 'inferXY ?buttonText "Infer unassigned nets" ?value t ?callback "gfRevOptions()")
        hiCreateBooleanButton(?name 'traceNear ?buttonText "Trace metal + vias" ?value t ?callback "gfRevOptions()")
        list(gfProbeOutput('xySummary) 'stretch 1)))
      totals
      hiCreateHorizontalBoxLayout('pairBar ?items list(
        list(hiCreateLabel(?name 'peerLabel ?labelText "Coupling by net") 'stretch 1)
        hiCreateLabel(?name 'topTitle ?labelText "Top")
        hiCreateSpinBox(?name 'limit ?range '(1 1000) ?value 10 ?callback "gfProbeLimit()")
        gfProbeButton('peerBtn "Inspect selected peer" "gfProbeFocusPeer()")))
      list(table 'stretch 1) gfProbeOutput('notice) actions))
  )
)

procedure(gfRevOptions()
  when(!gfProbeBusy && gfProbePanel && hiIsFormDisplayed(gfProbePanel) &&
       gfProbeSide=="maskLayout" && !gfProbeManual
    gfProbeRead("maskLayout"))
)
procedure(gfProbeClose()
  gfRevDismiss()
  gfRevSource=nil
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
    gfProbeChild=nil
    gfProbeSide=base~>cellViewType
    gfProbeManual=nil
    gfProbeLast=nil
    gfProbeBusy=nil
    unless(gfProbePanel
      hiCreateLayoutForm('gfProbePanel "goldFishToolkit  |  Net Inspector" gfProbeControls()
        ?initialSize list(740 630) ?buttonLayout 'Empty ?dialogStyle 'modeless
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
; Current rubber band and its fixed prefix. All lengths are in layout um.
procedure(gfLiveDistance(a b)
  sqrt((xCoord(b)-xCoord(a))**2 + (yCoord(b)-yCoord(a))**2)
)
procedure(gfLiveLengths(points tip)
  let((prev (fixed 0.0) seg)
    foreach(p points
      when(prev fixed=fixed+gfLiveDistance(prev p))
      prev=p)
    when(prev && tip
      seg=gfLiveDistance(prev tip)
      when(seg>0 list(seg fixed+seg))))
)
procedure(gfLiveText(layer width lens showL total)
  let((values label sum firstLine)
    when(lens && gfStack && numberp(width) && width>0
      values=gfTraceRC(layer car(lens) width)
      firstLine=sprintf(nil "%s   %.4g x %.4g um" layer float(car(lens)) float(width))
      label=if(values then
        sprintf(nil "R %s   C %s" gfFmt(car(values) " ohm") gfFmt(cadr(values) " fF"))
      else "No CSV match")
      when(showL && caddr(values)
        label=strcat(label "   Liso " gfFmt(caddr(values) " pH")))
      when(total && values && cadr(lens)>car(lens)
        sum=gfTraceRC(layer cadr(lens) width nil))
      list(firstLine label when(sum
        sprintf(nil "Path   %s   %s" gfFmt(car(sum) " ohm") gfFmt(cadr(sum) " fF"))))))
)
; Path exposes the free pointer even when the command constrains the
; endpoint. Wire already reports its adjusted pointer in normal modes.
procedure(gfLiveTip(a b mode cmd)
  let((dx dy d)
    when(a && b
      dx=xCoord(b)-xCoord(a)
      dy=yCoord(b)-yCoord(a)
      d=min(abs(dx) abs(dy))
      cond(
        (member(mode '("L90XFirst" "L90YFirst")) b)
        (cmd=="Wire" || mode=="anyAngle" b)
        (mode=="diagonal" && d*2>=max(abs(dx) abs(dy))
          list(xCoord(a)+if(dx<0 then -d else d) yCoord(a)+if(dy<0 then -d else d)))
        (member(mode '("diagonal" "orthogonal"))
          if(abs(dx)>=abs(dy) then list(xCoord(b) yCoord(a)) else list(xCoord(a) yCoord(b))))
        (t nil))))
)
procedure(gfLivePoints(pts tip mode)
  let((a corner)
    a=car(last(pts))
    when(a && tip
      case(mode
        ("L90XFirst" corner=list(xCoord(tip) yCoord(a)))
        ("L90YFirst" corner=list(xCoord(a) yCoord(tip)))))
    if(corner && !equal(corner a) && !equal(corner tip) then append(pts list(corner)) else pts))
)

; Window-local transient graphics. Do not touch the database, edit command,
; selection, bindkeys, or the highlighting used by the inspector.
unless(boundp('gfLiveEpoch) gfLiveEpoch=0)
gfLiveEpoch=gfLiveEpoch+1
gfLiveWin=nil
gfLiveCV=nil
gfLiveMark=nil
gfLiveLast=nil
gfLiveInput=nil
procedure(gfLiveErase(@optional replacing)
  when(gfLiveMark
    errset(geDeleteHilightSet(gfLiveMark) nil)
    gfLiveMark=nil
    unless(replacing geRefresh()))
  gfLiveInput=nil
  gfLiveLast=nil
)
procedure(gfLiveStop()
  gfLiveEpoch=gfLiveEpoch+1
  gfLiveErase()
  gfLiveWin=nil
  gfLiveCV=nil
  when(gfTracePanel gfTracePanel->liveState->value="Off")
  t
)
procedure(gfLivePlace(box screen start tip width lines)
  let((x0 y0 x1 y1 h x y margin dx dy gap)
    x0=xCoord(car(box))
    y0=yCoord(car(box))
    x1=xCoord(cadr(box))
    y1=yCoord(cadr(box))
    h=min((x1-x0)/42.0 15.0*(x1-x0)/max(1 xCoord(cadr(screen))-xCoord(car(screen))))
    dx=abs(xCoord(tip)-xCoord(start))
    dy=abs(yCoord(tip)-yCoord(start))
    margin=min((x1-x0)*0.49 h*(1+0.47*max(strlen(car(lines)) strlen(cadr(lines)) strlen(caddr(lines) || ""))))
    gap=width/2.0+1.15*h
    x=(xCoord(start)+xCoord(tip))/2.0
    y=(yCoord(start)+yCoord(tip))/2.0
    when(dx>0 && dy>0 gap=gap+min(0.5*min(dx dy) margin*min(dx dy)/max(dx dy)))
    if(dy>dx then
      x=x+if(x+gap+2*margin<x1 then gap+margin else -gap-margin)
    else
      y=y+if(y+gap+5*h<y1 then gap+1.95*h else -gap-1.35*h))
    list(max(x0+margin min(x1-margin x)) max(y0+3.5*h min(y1-1.5*h y)) h))
)
procedure(gfLiveDraw(win key start tip width labels)
  let((pos x y h)
    unless(equal(key gfLiveLast)
      gfLiveErase(t)
      pos=gfLivePlace(hiGetViewBBox(win) hiGetAbsWindowScreenBBox(win) start tip width labels)
      x=car(pos)
      y=cadr(pos)
      h=caddr(pos)
      gfLiveMark=geCreateWindowHilightSet(win list("y0" "drawing") nil)
      unless(gfLiveMark error("Cannot create live routing overlay.\n"))
      foreach(txt labels
        when(txt
          geAddHilightLabel(gfLiveMark list(x y) txt "lowerCenter" "R0" "stick" h nil))
        y=y-1.55*h)
      gfLiveMark~>enable=t
      gfLiveLast=key
      geRefresh()))
)
procedure(gfLivePoll(win)
  let((cmd raw pts layer width tip start lens labels mode pos state)
    when(hiGetCurrentWindow()==win
      cmd=hiGetCurrentCmd(win)
      when(member(cmd '("Path" "Wire"))
        raw=hiGetCurrentEnterFunPoints()
        pos=hiGetScreenPoint(win)
        when(raw && pos
          layer=car(leGetEntryLayer())
          width=leGetEnv(if(cmd=="Path" then "pathWidth" else "wireWidth"))
          mode=win~>snapMode
          state=list(cmd raw pos layer width mode hiGetViewBBox(win) hiGetAbsWindowScreenBBox(win)
            gfTracePanel->liveL->value gfTracePanel->liveTotal->value))))
    unless(equal(state gfLiveInput)
      when(state
        pts=foreach(mapcar item raw if(listp(car(item)) then car(item) else item))
        tip=gfLiveTip(car(last(pts)) hiGetPoint(win) mode cmd)
        pts=gfLivePoints(pts tip mode)
        start=car(last(pts))
        lens=gfLiveLengths(pts tip)
        labels=gfLiveText(layer width lens gfTracePanel->liveL->value
          cmd=="Path" && gfTracePanel->liveTotal->value))
      if(labels then
        gfLiveDraw(win list(start tip labels hiGetViewBBox(win) hiGetAbsWindowScreenBBox(win))
          start tip width labels)
      else
        gfLiveErase())
      gfLiveInput=state))
)
procedure(gfLiveTick(epoch)
  when(epoch==gfLiveEpoch && gfLiveWin
    if(member(gfLiveWin hiGetWindowList('window)) && gfStack &&
       gfLiveCV==car(errset(geGetEditCellView(gfLiveWin) nil)) &&
       errset(gfLivePoll(gfLiveWin) t) then
      when(epoch==gfLiveEpoch hiRegTimer(sprintf(nil "gfLiveTick(%d)" epoch) 1))
    else
      gfLiveStop()))
)
procedure(gfLiveStart()
  let((win cv)
    win=hiGetCurrentWindow()
    cv=car(errset(geGetEditCellView(win) nil))
    cond(
      (!gfStack gfTracePanel->traceMsg->value="Load the LayerStack CSV first.")
      (!cv || cv~>cellViewType!="maskLayout" || cv~>libName!=gfTraceLib ||
       cv~>cellName!=gfTraceCell || (gfTraceView && cv~>viewName!=gfTraceView)
       gfTracePanel->traceMsg->value="Activate the matching layout, then click Start live.")
      (cv~>mode=="r" gfTracePanel->traceMsg->value="Open the layout for editing first.")
      (t
        gfLiveStop()
        gfLiveWin=win
        gfLiveCV=cv
        gfTracePanel->liveState->value=sprintf(nil "On   |   %s / %s" cv~>libName cv~>cellName)
        gfTracePanel->traceMsg->value="Draw a Path or Wire. Close keeps live estimates on. Stop live turns them off."
        gfLiveTick(gfLiveEpoch))))
)

gfTracePanel=nil
gfTraceLib=nil
gfTraceCell=nil
gfTraceView=nil
gfTraceMarks=nil
procedure(gfTraceClean()
  let((had)
    when(gfTraceMarks
      had=t
      errset(geDeleteHilightSet(gfTraceMarks) nil)
    )
    gfTraceMarks=nil
    when(had && isCallable('geRefresh) geRefresh())
  )
)

procedure(gfTraceImport()
  let((form result)
    form=gfTracePanel
    gfTraceClean()
    form->estimates->choices=nil
    gfImportMessage="Check the CSV filename, columns and Python helper."
    result=errset(gfLoadLayerStack(form->traceFile->value) nil)
    form->traceMsg->value=if(result then sprintf(nil "%d layers loaded. Click Start live, or select existing traces." car(result))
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
        hiCreateHorizontalBoxLayout('liveRow ?items list(
          gfProbeButton('startLive "Start live" "gfLiveStart()")
          gfProbeButton('stopLive "Stop live" "gfLiveStop()")
          list(gfProbeOutput('liveState) 'stretch 1)
          hiCreateBooleanButton(?name 'liveTotal ?buttonText "Path total" ?value t)
          hiCreateBooleanButton(?name 'liveL ?buttonText "Liso" ?value nil)))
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
        ?initialSize list(730 415) ?buttonLayout 'Empty ?dialogStyle 'modeless
        ?callback list("gfTraceClean()" "gfTraceClean()")))
    unless(gfLiveWin gfTracePanel->liveState->value="Off")
    gfTracePanel->traceTitle->value=sprintf(nil "%s / %s   |   Layer stack" gfTraceLib gfTraceCell)
    gfTracePanel->traceFile->value=gfStackFile
    gfTracePanel->estimates->choices=nil
    gfTracePanel->traceMsg->value=if(gfStack then "Use Start live for Path / Wire, or select existing traces to estimate."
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
    append(when(layout list(hiCreateMenuItem(?name 'gfStopLiveItem ?itemText "Stop Live Estimates" ?callback "gfLiveStop()")))
    list(hiCreateMenuItem(?name 'gfClearItem ?itemText "Clear All Overlays" ?callback "gfLiveStop() gfPexClearAll()"))))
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
       itemSelectOffGrid itemAngle itemFix45 itemSnap itemStair itemStairTop
       itemClear itemSettings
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

    itemStair = hiCreateMenuItem(
      ?name 'gfMenuItemCreateStairLine
      ?itemText "Create Stair Line..."
      ?callback "gfCBStairLine()"
    )

    itemStairTop = hiCreateMenuItem(
      ?name 'gfMenuItemStairLineTop
      ?itemText "Create Stair Line..."
      ?callback "gfCBStairLine()"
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
        itemStair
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
        itemStairTop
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
    foreach(win remove(hiGetCIWindow() hiGetWindowList('window))
      gfInstallMenu(win !boundp('gfMenuWithStairLine)))
    gfMenuWithStairLine = t
    gfMenuWithInspector = t
    t
  )
)

procedure(gfInstallBindKeys()
  let((old)
    when(gfInstallStairLineBindKey && isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      old=hiGetBindKey("Layout" gfStairLineBindKey)
      when(!old || old==""
        hiSetBindKey("Layout" gfStairLineBindKey "gfStairLineGUI()"))))
)

when(isCallable('deRegUserTriggers) && isCallable('hiGetCurrentWindow)
  gfRegisterMenuTriggers()
  gfRegisterSch()
  gfInstallBindKeys()
  gfSchInspectorInstalled=t
)
printf("goldFishToolkit loaded. Use gfPrintSettings() to inspect options.\n")
