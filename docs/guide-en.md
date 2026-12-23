# goldFishToolkit user guide

[Back to the README](../README.md) · [中文](guide-zh.md)

## Load the toolkit

Keep [goldFishToolkit.il](../goldFishToolkit.il) and [gfParasitics.py](../gfParasitics.py) together. Use Linux with Virtuoso and `/usr/bin/python3` (3.9 or later recommended). The importer uses only the Python standard library. Avoid single quotes and newlines in paths.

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
- **No OA net** indicates that the selected object has no readable net assignment. Select another connected shape or use **Inspect net** by name.
- **DSPF points if no shapes** draws up to 64 sampled locations per net if no layout figures are available. Check the origin, orientation and µm scale before using this fallback. These points cannot establish connectivity. Inspection operates at the current edit level without tracing through instances.
- **Labels** toggles overlay text. The separate **Annotate Layout + Schematic…** action supports batch annotation. A blank filter requests up to 30 nets per view by declared total capacitance.

### DSPF compatibility

Use one self-contained, UTF-8 flat DSPF containing a `*|DSPF` version header, one `.SUBCKT`, at least one `*|NET`, and `.ENDS`. Content determines acceptance. Ordinary SPICE files, RVE scripts, external includes and multiple subcircuits are unsupported. The importer handles single-line R/C records and `*|P`, `*|I` and `*|S` nodes. It stops at the instance section or subcircuit end. It does not evaluate arbitrary multiline expressions or models.

Imports run synchronously on the local machine. Allow time for large files. Subsequent queries use an in-memory index. Failed imports clear the previous index.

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

Run `/usr/bin/python3 -B -m unittest discover -s tests -v` from the repository root. With Cadence installed, `bash verify_goldFishToolkit.sh` creates a temporary library and reports `ALL PASS 135` on success. Set `DBACCESS` to override the executable path.

Keep private stacks and netlists outside the repository or under the ignored `local/` directory. The template and fictional examples are tracked. Replacing them with project data can expose that data in a commit.
