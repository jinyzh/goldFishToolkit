# goldFishToolkit user guide

[Back to the README](../README.md) · [中文](guide-zh.md)

## Load the toolkit

Keep [goldFishToolkit.il](../goldFishToolkit.il) and [gfParasitics.py](../gfParasitics.py) together. Use Linux with Virtuoso and `/usr/bin/python3` (Python 3.6 or later). The importer uses only the Python standard library. Avoid single quotes and newlines in paths.

In the CIW, choose **Tools → SKILL IDE… → File → Open**. Open the SKILL file and choose **Load** from the editor’s context menu. This loads the toolkit for the current session. If the menu is missing in an existing window, open the view again.

## Inspect a net

1. Open **goldFishToolkit → Parasitics → Net Inspector…** in layout or **goldFishToolkit → Net Inspector…** in the schematic.
2. Use **Open schematic** or **Open layout**. These buttons raise the matching editor or open the default view read-only. Open custom views manually. Use a single layout and schematic of the same library and top cell. If several views of the same type match, the tool reads the first matching selection. Reopen the panel from the target cell to switch designs.
3. Browse to a flat DSPF and click **Load DSPF**. The top cell must exactly match the name in `.SUBCKT`. Without a file, you can still highlight nets with matching names.
4. Leave **Auto sync** on. Select a wire or a connected layout shape. The panel checks for changes roughly every 0.3 seconds. Selecting several shapes on one net is fine. Multiple distinct nets or clearing the active selection clears the display. Switching focus alone leaves the result in place.
5. Click a coupling row to show the neighbor in a second color. **Fit highlight** zooms the layout to the marked area. The display uses y0 and y3, so colors depend on display settings. The status line reports highlighted geometry counts for layout (L) and schematic (S).
6. Click **Inspect selected peer** to follow a neighbor, or use **Inspect net** for a direct query. **Read layout** and **Read schematic** restore the selection from a specific editor. Turn off **Auto sync** to hold a result. **Clear highlights** and closing the panel remove its temporary overlays.

The most recent changed selection controls the panel. If both selections change within a polling interval, the active editor takes priority when available. Highlighting does not change the other editor’s selection.

![Net Inspector showing the coupling table](images/Net-Inspector.png)

### Reading results

| Field | Interpretation |
| --- | --- |
| Total C | Total declared by the DSPF net header, in fF. It can differ from the sum of parsed components. |
| Ground C | Sum of capacitors to node 0 or a declared ground. |
| Coupled C | Sum of capacitors to other nets. Summing across nets counts each pair twice. |
| Max segment R | Largest resistor on the net in Ω. N/A means no segment was found. Calculate end-to-end resistance separately. |
| R segments | Number of attributed resistors. |
| Cc (fF) and Elements | Sum and count of all coupling capacitors for the selected pair. |
| % of Cc | Pair capacitance divided by total coupling, including neighbors outside the displayed list. |
| Top | Number of rows to show, from 1 to 1000. Defaults to 10, largest first. |
| unassigned RC | Elements that could not be attributed reliably. A nonzero count can indicate incomplete results. |

In [ProbeDemo.dspf](../examples/ProbeDemo.dspf), OUT and INP share 2.50 fF and 1.25 fF. Their combined 3.75 fF accounts for 37.50% of OUT’s 10 fF coupling. To reproduce the two screenshots, create matching views of `ProbeDemo` in a scratch library. Add wires and conductive shapes with OA nets named `OUT` and `INP`, select OUT, then pick INP in the table.

[Layout screenshot](images/Layout-highlight.png) · [Schematic screenshot](images/Schematic-highlight.png)

### Names and connectivity

- **Map names…** associates one DSPF net with an OA name in each view. Choose the DSPF entry, click **Look up**, then use **Use layout selection** and **Use schematic selection** or type the names. Click **Apply**. **Remove** restores default matching. Ambiguous reverse matches require manual lookup. Session mappings reset on a change of DSPF top name.
- **DSPF points if no shapes** draws up to 64 sampled locations per net if no layout figures are available. Check the origin, orientation and µm scale before using this fallback. These points cannot establish connectivity.
- **Labels** toggles overlay text. The separate **Annotate Layout + Schematic…** action supports batch annotation. A blank filter requests up to 30 nets per view by declared total capacitance.

### Reverse lookup for unassigned metal

Update both the SKILL file and the Python helper, reload the toolkit and click **Load DSPF** again. Check the indexed point count. Confirm that coordinates use the layout units, origin and orientation. Disable **Infer unassigned nets** and **DSPF points if no shapes** if the coordinate systems differ.

Leave **Auto sync**, **Infer unassigned nets** and **Trace metal + vias** on. Select one rectangle, polygon, path, path segment or via. Use **Read layout** to repeat the query after an edit.

1. **Layout** uses the OA net and session mappings. A known OA assignment takes precedence over all location evidence.
2. **Pin / label** checks touching pins on the same layer and recognizable labels whose origins are inside the selected contour.
3. **XY + layer** checks explicitly tagged nodes (`LAYER=name` or `$LAYER=name`) on the matching layer. **XY only** uses untagged coordinates. It may pick up projections from other layers.
4. **Connected** follows touching drawing and pin shapes on the same layer and standard or custom vias with a known pair of layers. The via origin must be inside the conductors on both sides.

The index includes all valid coordinates from `*|S`, `*|P` and `*|I`, deduplicated per net and layer. Only the display preview is limited to 64 samples per net. After spatial filtering, the point must lie on or inside the actual contour.

Multiple candidates at one priority, or a sole untagged candidate with all hits covered by other layers at the current edit level, open **Net candidates**. Choose a row and click **Inspect candidate**. The hit count is not a connectivity guarantee. Lookup leaves the OA design unchanged.

![Candidate selection](images/Net-candidates.png)

Tracing is bounded to 128 objects with additional neighborhood and complexity limits. It works at the current edit level. It does not flatten instances or infer connections through arbitrary cut shapes or arrays. Verify inferred connectivity with OA, LVS or the extraction tool.

### Hierarchical net names

Use **Inspect net** with the full path, for example `XI3/DD`. Layout lookup follows individual instances and projects child figures using their transforms. It tries the instance name as supplied, then allows removal of a leading SPICE X. Exact net names win. Case-insensitive lookup requires a unique match. A missing hierarchy path never falls back to the same leaf name at the top level.

With the top schematic open, click **Open child** to highlight the internal wire in the default child schematic. An existing view is reused, otherwise it opens read-only. For a coupling partner, use **Inspect selected peer** first. Auto sync remains attached to the original top cell. Batch annotations report child paths separately. Use **Map names…** when names differ. A bus bundle without an individual wire, an unresolved instance or a generated extraction name can prevent highlighting.

### DSPF compatibility

Use one self-contained, UTF-8 flat DSPF containing a `*|DSPF` version header, one `.SUBCKT`, at least one `*|NET`, and `.ENDS`. Content determines acceptance. Ordinary SPICE files, RVE scripts, external includes and multiple subcircuits are unsupported. The importer handles single-line R/C records and `*|P`, `*|I` and `*|S` nodes. It stops at the instance section or subcircuit end. It does not evaluate arbitrary multiline expressions or models.

Imports run synchronously on the local machine. Allow time for large files. Subsequent queries use an in-memory index. Failed imports clear the previous index.

## Live estimates while routing

1. In an editable layout, open **goldFishToolkit → Parasitics → Trace Estimator…**, choose a matching layer stack and click **Load CSV**. DSPF is optional.
2. Click **Start live**, check the active cell next to **On**, then close the panel if desired. Use the native **Create Path** or **Create Wire** command. Click the first point and move the pointer.
3. The temporary label shows the layer, length × width in µm, DC resistance in ohms and capacitance to the CSV reference in fF. **Path total** adds cumulative R and C after a bend. Enable **Liso** to show isolated strip inductance in pH for sufficiently long straight segments.
4. Finishing, cancelling or leaving the canvas clears the current label. The next route shows estimates automatically. Click **Stop live** or **Parasitics → Stop Live Estimates** to disable it. Restart after reloading the CSV or toolkit, or closing the target window.

![Live estimate beside a native route](images/Live-routing.png)

The tool samples one window about every 100 ms and skips unchanged inputs. It leaves commands, bindkeys, nets and layout data untouched. The highlight uses display resource y0. For **No CSV match**, add the OA layer name to the aliases column and reload. **N/A** indicates missing model data.

Estimates use the active layer, command width and preview centerline. Path totals assume a uniform layer and width. Wire shows the current segment only. Bends, end effects, vias, neighbors and actual return paths are outside the model. Special snapping, automatic routing, width changes and layer changes can affect the final geometry. Check completed shapes with **Estimate selection** and verify with PEX or EM simulation.

## Estimate a trace

Open **Trace estimator…** from the panel, or **Parasitics → Trace Estimator…** in layout. Choose a CSV and click **Load CSV**. Select a Path, PathSeg or rectangle and click **Estimate selection**. Repeat after editing geometry. **Clear labels** removes estimate overlays. Reload the CSV when changing process or corner. DSPF is optional for this tool.

Make a private copy of [LayerStack.csv](../LayerStack.csv). The [example](../LayerStack_example.csv) uses fictional data. Use UTF-8, comma separators, decimal points and one row per conductor. Leave unknown fields blank.

| Column | Meaning |
| --- | --- |
| layer | Required, case-sensitive layer name. Include a separate row for any reference plane. |
| aliases | Optional layout names separated by a vertical bar. All names and aliases must be unique. |
| z_bottom_um | Bottom surface height relative to a common datum in µm. |
| thickness_um | Conductor thickness in µm. |
| rs_ohm_sq | Sheet resistance for the selected temperature and corner in Ω/□. |
| reference_layer | Name of an assumed continuous reference conductor above or below the trace. |
| er_eff | Effective relative permittivity between the conductors. |
| c_area_fF_um2 | Optional calibrated capacitance per unit area in fF/µm². Overrides the dielectric calculation. |
| c_edge_fF_um | Optional combined contribution from both long edges in fF/µm. Defaults to zero. |

- **Rdc** equals sheet resistance times length divided by width. Paths use centerline length. Rectangles use the long dimension for current flow. End extensions and corner corrections are omitted.
- **C** equals length × (width × area coefficient + edge coefficient). Without a calibrated area coefficient, the tool uses 0.0088541878128 × effective relative permittivity divided by the gap between facing surfaces in µm. If neither value is available, C is unavailable.
- **Liso** uses an [isolated straight conductor approximation, Figure 11.28](https://www.analog.com/media/en/training-seminars/design-handbooks/Linear-Design-Seminar-1995/Section11.pdf#page=33). A straight segment must be at least ten times the sum of width and thickness. Return paths, mutual inductance, shielding and high-frequency losses are omitted.

Estimates assume layout units of µm. Each shape is independent. Overlap, multilayer connectivity, actual plane coverage, vias and arbitrary polygon current paths are outside the model. Use PEX or EM simulation for final checks.

## Power FET routing with Create Stair Line

In an editable layout, choose **goldFishToolkit → Create Stair Line…** or **Layout Utilities → Create Stair Line…**. The default shortcut is `%` if the key is free. The existing `gfStairLineGUI()`, `StairLineGUI()` and `CreateStairLine()` entry points are available.

1. Check the target cell and **Grid** at the top. Choose a layer and purpose, or use **Use Current Entry Layer**. Reopen the panel from the target layout after switching windows or technologies.
2. Set the left and right widths, horizontal length and number of horizontal runs. Defaults are 70, 10, 400 and 6 in layout units. Both widths must be positive. The left side must be at least as wide as the right side. Equal widths yield a rectangular outline.
3. Choose **Pick in layout** and click the lower-left corner, or press Esc to cancel. Alternatively, set X and Y in edit coordinates and click **Place at X/Y**. The origin snaps to the nearest grid point. Placement leaves the clipboard intact. The legacy `gfStairLinePlaceByPaste` flag selects point picking or panel coordinates for calls with no arguments.
4. Check the reported location and run **Layout Utilities → Select Off-Grid or Non-45 Edges**. The tool creates one polygon. Device placement, vias and net assignments remain separate operations. Verify DRC, current density and connectivity for the target process.

![Stair line form](images/Create-Stair-Line.png)

### Grid and remainder handling

The tool uses `gfSnapGrid` (default 0.005). The grid must span a whole number of database units. Specify dimensions in whole grid ticks. Off-grid dimensions are rejected to preserve the requested geometry. For N runs (2 to 1000), a taper needs at least N−1 ticks of width difference and at least N horizontal ticks after subtracting that difference from the total length.

At a 0.005 grid, the defaults give five 45° drops of 12 and six runs totaling 340. The 68,000 available horizontal ticks split into four runs of 11,333 and two of 11,334. Drop remainders are distributed independently. Each diagonal has equal absolute X and Y travel. Geometry is checked again after creation. A polygon failing the grid or angle checks is removed.

![Metal taper in layout](images/Stair-metal.png)

## Grid and 45° checks

Open **goldFishToolkit → Layout Utilities**. Checks apply to the current edit level. The default `gfSnapGrid` is 0.005 layout units and must correspond to an integer number of database units.

| Action | Behavior |
| --- | --- |
| Select Off-Grid or Non-45 Edges | Checks polygon vertices and the closing edge, path centerlines and outlines, rectangle corners, and instance or array origins. |
| Select Non-45 Edges Only | Flags edges outside the eight allowed directions, zero-length edges and outlines that cannot be verified. The CIW reports edge indices and endpoints. |
| Snap Selected (Translate Only) | Preserves dimensions. A rectangle can still have an off-grid corner after translation. Read CIW warnings. |
| Fix Selected Polygon / Path (Grid + 45) | Adjusts eligible vertices by at most one grid step per point. Check spacing, critical dimensions and connectivity afterward. |

Vertex repair is limited to simple polygons and paths with up to 256 vertices. It skips PathSegs, connected or pinned objects, fixed or grouped figures, parent/child objects and generated refill geometry. Width and end styles are preserved. A repaired centerline can still leave an off-grid outline. Check the CIW and rerun the checks.

**Hierarchical Pin Refill** can replace generated geometry for selected top-level instances or the entire edit level. **Clear steiner / BBox Fix** removes Steiner data. Test these operations and all geometry edits on a copy first.

## Tests and private files

Run `/usr/bin/python3 -B -m unittest discover -s tests -v` from the repository root. With Cadence installed, `bash verify_goldFishToolkit.sh` creates a temporary library and reports `ALL PASS 207` on success. Set `DBACCESS` to override the executable path.

Keep private stacks and netlists outside the repository or under the ignored `local/` directory. The template and fictional examples are tracked. Replacing them with project data can expose that data in a commit.
