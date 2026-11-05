# FPGA 3D Graphics Accelerator — Master Implementation & Verification Plan

**Project:** FPGA 3D Graphics Accelerator (4-to-8 Core Parallel Wireframe Engine, 640x480 @ 60 FPS VGA, Zero-Multiplier CORDIC Q8.8 Fixed-Point Pipeline)  
**Author:** Quintus (`quintus-prime`, Research Methodologist)  
**Date:** 2026-11-05  
**Status:** Pre-Registered Phase 1 Execution & Verification Plan  

---

## 1. Executive Overview & Methodological Approach

The FPGA 3D Graphics Accelerator implements a complete hardware 3D wireframe rendering pipeline driving an industry-standard **640x480 @ 60 FPS VGA display (25.175 MHz pixel clock)** using a parameterized **4-core to 8-core parallel processing engine** (`NUM_CORES` = 4 or 8). All 3D transformations and projections operate on **16-bit signed Q8.8 fixed-point coordinates** using **shift-and-add CORDIC rotation** and shift-add reciprocal depth scaling—requiring **zero hardware DSP multipliers (`*`, `/`, `%`)** in the arithmetic datapath.

To ensure that every module is falsifiable and independently verified before integration, the build follows a **strict bottom-up dependency order** across 11 RTL modules (`rtl/*.v`) paired one-to-one with 11 self-checking testbenches (`tb/tb_*.v`), governed by prospective pass/fail decision rules.

---

## 2. Complete Work Breakdown Across Phases 1, 2, 3, and 4

### Phase 1: Architecture Specification, Interface Contract, Resource Budget & Verification Plan
- **Objective:** Establish unambiguous architectural specifications, cycle-accurate module interfaces, resource/timing budgets, and pre-registered verification gates prior to RTL implementation.
- **Deliverables:**
  1. `docs/PLAN.md` *(Quintus)* — Complete 4-phase work breakdown, strict bottom-up 11-module RTL dependency order, 11 testbench suite specification, prospective verification criteria, and methodological sign-off.
  2. `docs/ARCHITECTURE.md` *(Onyx)* — Complete interface contract defining parameters (`NUM_CORES`, `FIXED_W=16`, `FRAC_BITS=8`, `SCREEN_W=640`, `SCREEN_H=480`), exact input/output port lists and bit widths for all 11 modules, Q8.8 fixed-point arithmetic conventions, 4-bank interleaved BRAM addressing scheme, and clock domain synchronization rules.
  3. `docs/RESOURCE_BUDGET.md` *(Soundwave)* — Quantitative LUT/FF/BRAM/DSP resource and timing budget comparing the 4-Core Engine (~35–45% LUT usage, low bus contention, 50+ MHz timing closure) vs. the 8-Core Engine (~70–85% LUT usage, round-robin/priority arbitration, high-vertex mesh throughput), plus VGA 25.175 MHz pixel clock and 60 FPS frame budget calculations.
- **Phase 1 Exit Gate:** All three specification documents exist, agree on module names, port signatures, Q8.8 data types, and pass/fail verification thresholds.

### Phase 2: Bottom-Up RTL Implementation & Physical Pin Constraints
- **Objective:** Implement synthesizable, lint-clean Verilog-2005/SystemVerilog-compatible RTL for all 11 hardware modules in strict bottom-up dependency order, plus physical FPGA I/O pin constraints.
- **Deliverables:**
  1. **Leaf Clock & Compute Datapath Modules (Levels 1–4):**
     - `rtl/clock_gen.v` (module `clock_gen`) — System clock to ~25 MHz VGA pixel clock divider/enable generator and synchronized reset release.
     - `rtl/cordic_rotator.v` (module `cordic_rotator`) — Iterative/pipelined 3D vector rotator in 16-bit Q8.8 fixed-point (yaw/pitch/roll around X/Y/Z axes) using strictly bit-shifts and additions/subtractions (zero DSP multipliers).
     - `rtl/depth_projector.v` (module `depth_projector`) — Perspective/orthographic depth scale projector mapping rotated 3D Q8.8 coordinates `(x, y, z)` to 2D viewport pixel coordinates `(px, py)` in `[0..639] x [0..479]` without hardware multipliers.
     - `rtl/line_rasterizer.v` (module `line_rasterizer`) — Integer Bresenham line drawing engine converting 2D projected endpoints `(x0, y0) -> (x1, y1)` into streaming pixel write requests with backpressure (`stall`/`grant`) support.
  2. **Composite Compute Core & Geometry/Control Modules (Levels 5–7):**
     - `rtl/compute_core.v` (module `compute_core`) — Instantiates `cordic_rotator`, `depth_projector`, and `line_rasterizer` into a single unified 3D edge processing unit.
     - `rtl/vertex_rom.v` (module `vertex_rom`) — Synchronous ROM storing 3D wireframe models (e.g., cube/octahedron/pyramid or dense 3D mesh edges) as pairs of 3D vertices in 16-bit Q8.8 format.
     - `rtl/core_dispatcher.v` (module `core_dispatcher`) — Master FSM controller that reads user input controls (buttons/switches), increments rotation angles per frame, fetches edge vertex pairs from `vertex_rom`, and dispatches edges across the `NUM_CORES` parallel `compute_core` instances.
  3. **Memory Subsystem, Display Controller & Top-Level Integration (Levels 8–11):**
     - `rtl/memory_arbiter.v` (module `memory_arbiter`) — Multi-core bus conflict resolver routing pixel write requests from `NUM_CORES` (4 to 8) compute cores to the 4 interleaved BRAM banks using round-robin/priority arbitration based on pixel coordinate LSBs, asserting per-core grant/backpressure signals so zero pixels are dropped.
     - `rtl/framebuffer_bram.v` (module `framebuffer_bram`) — 4-bank interleaved dual-port BRAM array covering 640x480 resolution; Port A handles concurrent bank writes/clears from `memory_arbiter`, while Port B provides continuous zero-latency read sweeps for `vga_controller`.
     - `rtl/vga_controller.v` (module `vga_controller`) — Industry-standard 640x480 @ 60 Hz VGA timing generator (800x525 total scan area: H=640+16+96+48, V=480+10+2+33) generating `hsync`, `vsync`, active video coordinates, `frame_done` pulse, and 12-bit/RGB DAC output signals.
     - `rtl/top.v` (module `top`) — Parameterized top-level integration (`#(parameter NUM_CORES = 4)`) connecting user buttons/switches, `clock_gen`, `vertex_rom`, `core_dispatcher`, `NUM_CORES` instances of `compute_core`, `memory_arbiter`, `framebuffer_bram`, and `vga_controller`.
  4. **FPGA Physical Constraints:**
     - `constraints/fpga_pin_constraints.xdc` — Xilinx XDC constraints mapping system clock, reset, rotation/model-select switches/buttons, 12-bit VGA R/G/B DAC pins, and `hsync`/`vsync` to physical FPGA I/O headers, plus clock period constraints.
- **Phase 2 Exit Gate:** All 11 RTL files and the XDC constraint file exist, compile cleanly with `iverilog -g2012 -Wall`, and contain zero forbidden arithmetic operators (`*`, `/`, `%`) in the datapath.

### Phase 3: Unit Testbench Suite, System Verification & Visual Frame Rendering
- **Objective:** Execute severe, falsifiable unit and system-level verification across all 11 modules using self-checking testbenches (`tb/tb_*.v`) and generate visual proof of rendered 3D wireframe frames in both 4-core and 8-core configurations.
- **Deliverables:**
  1. **11 Self-Checking Testbenches (`tb/tb_*.v`):**
     - Each testbench stimulates its target DUT across nominal, boundary, and corner cases, checks outputs cycle-by-cycle against golden mathematical/behavioral models, and prints deterministic `PASS` / `FAIL` verdicts.
  2. **Multi-Core Configuration Sweeps (`NUM_CORES = 4` and `NUM_CORES = 8`):**
     - Full top-level simulation verifying complete frame clear, edge dispatch, CORDIC rotation, depth projection, Bresenham rasterization, 4-bank arbitrated BRAM writes, and VGA scanout.
  3. **Visual Framebuffer Artifacts:**
     - Rendered 640x480 PNG wireframe images exported from simulation framebuffer dumps verifying geometrically accurate 3D perspective projections across models and core counts.
- **Phase 3 Exit Gate:** 11/11 testbenches pass with 0 errors and 0 `iverilog -Wall` warnings; both 4-core and 8-core top-level simulations pass and produce verified visual renders.

### Phase 4: Final Audit, Documentation Synthesis & Sign-Off
- **Objective:** Perform independent adversarial and methodological verification of all deliverables, confirm adherence to all hardware readiness criteria, and publish the final verification report.
- **Deliverables:**
  1. Complete verification log summary covering all 11 testbenches (`tb/tb_*.v`), zero-DSP static code audit, and timing/resource checks.
  2. Updated `docs/` and `.arkenos/BOARD.md` with final verified metrics and visual artifact links.
- **Phase 4 Exit Gate:** 100% pass rate across all 11 unit/system testbenches, zero warnings, zero synthesis blockers, and final sign-off by Quintus and Optimus.

---

## 3. Strict Bottom-Up RTL Dependency Order (11 Modules)

Every module must be built and verified in the exact order below so that no higher-level module is integrated before its dependencies have passed unit verification:

| Order | RTL File Path | Module Name | Dependency Level | Dependencies (Instantiates) | Primary Function |
| :---: | :--- | :--- | :---: | :--- | :--- |
| **1** | `rtl/clock_gen.v` | `clock_gen` | Level 0 (Leaf) | None | Generates pixel clock enable / 25 MHz VGA clock domain and synchronized reset from system clock. |
| **2** | `rtl/cordic_rotator.v` | `cordic_rotator` | Level 0 (Leaf) | None | Rotates 3D Q8.8 vectors `(x, y, z)` by yaw/pitch/roll angles using only bit-shifts and additions (zero DSP multipliers). |
| **3** | `rtl/depth_projector.v` | `depth_projector` | Level 0 (Leaf) | None | Projects rotated 3D Q8.8 coordinates onto 2D 640x480 viewport coordinates `(px, py)` using shift-add depth scaling. |
| **4** | `rtl/line_rasterizer.v` | `line_rasterizer` | Level 0 (Leaf) | None | Bresenham integer line drawer converting 2D endpoints `(x0,y0)-(x1,y1)` into streaming pixel writes with stall/backpressure support. |
| **5** | `rtl/compute_core.v` | `compute_core` | Level 1 (Composite) | `cordic_rotator`, `depth_projector`, `line_rasterizer` | Complete per-core 3D edge pipeline: rotates both vertices of an edge, projects to 2D, and rasterizes pixels. |
| **6** | `rtl/vertex_rom.v` | `vertex_rom` | Level 0 (Leaf) | None | Stores 3D wireframe model edge lists as Q8.8 vertex pairs `(v0, v1)` indexed by model select and edge ID. |
| **7** | `rtl/core_dispatcher.v` | `core_dispatcher` | Level 1 (Control) | None (interfaces with `vertex_rom` & `compute_core` array) | Master FSM that manages frame clear, fetches edges from `vertex_rom`, and dispatches work across `NUM_CORES` cores. |
| **8** | `rtl/memory_arbiter.v` | `memory_arbiter` | Level 1 (Interconnect) | None | Resolves simultaneous pixel write requests from `NUM_CORES` (4 or 8) cores across 4 interleaved BRAM banks via round-robin arbitration. |
| **9** | `rtl/framebuffer_bram.v` | `framebuffer_bram` | Level 1 (Storage) | None | 4-bank interleaved dual-port BRAM (640x480 pixels); Port A for arbitrated parallel writes/clears, Port B for zero-latency VGA reads. |
| **10** | `rtl/vga_controller.v` | `vga_controller` | Level 1 (Display) | None | 640x480 @ 60 Hz VGA sync/timing generator (`hsync`, `vsync`, `pixel_x`, `pixel_y`, `video_active`, `frame_done`, RGB DAC output). |
| **11** | `rtl/top.v` | `top` | Level 2 (System Top) | `clock_gen`, `vertex_rom`, `core_dispatcher`, `compute_core` (x`NUM_CORES`), `memory_arbiter`, `framebuffer_bram`, `vga_controller` | Full parameterized (`NUM_CORES = 4` or `8`) 3D graphics accelerator top-level module. |

---

## 4. Complete Testbench Suite (11 Self-Checking Testbenches)

Each RTL module is paired with a dedicated, standalone, self-checking testbench in `tb/`:

| Order | Testbench File Path | Target DUT Module | Required Files for Compilation | Core Falsification / Verification Checks |
| :---: | :--- | :--- | :--- | :--- |
| **1** | `tb/tb_clock_gen.v` | `clock_gen` | `rtl/clock_gen.v` | Verifies reset synchronization, pixel clock divider ratio / enable duty cycle, and glitch-free startup. |
| **2** | `tb/tb_cordic_rotator.v` | `cordic_rotator` | `rtl/cordic_rotator.v` | Tests 0 deg, 45 deg, 90 deg, 180 deg, and arbitrary 3D rotations; verifies Q8.8 accuracy within bounded LSB tolerance and vector norm invariance. |
| **3** | `tb/tb_depth_projector.v` | `depth_projector` | `rtl/depth_projector.v` | Verifies perspective foreshortening (farther Z yields smaller screen offset from center `(320, 240)`), viewport clamping (`[0..639]`, `[0..479]`), and near-plane safety. |
| **4** | `tb/tb_line_rasterizer.v` | `line_rasterizer` | `rtl/line_rasterizer.v` | Tests horizontal, vertical, diagonal, steep, shallow, and single-point lines across all 8 octants, plus mid-line `pixel_ack`/`stall` backpressure holding without dropping or duplicating pixels. |
| **5** | `tb/tb_compute_core.v` | `compute_core` | `rtl/cordic_rotator.v`, `rtl/depth_projector.v`, `rtl/line_rasterizer.v`, `rtl/compute_core.v` | End-to-end single-core test: feeds 3D Q8.8 edge `(v0, v1)` + rotation angles, verifies `busy`/`done` handshake and continuous 2D pixel stream connecting projected endpoints. |
| **6** | `tb/tb_vertex_rom.v` | `vertex_rom` | `rtl/vertex_rom.v` | Reads all edges for all supported models (`model_sel`), verifying valid edge counts (`num_edges > 0`) and non-degenerate Q8.8 vertex coordinates. |
| **7** | `tb/tb_core_dispatcher.v` | `core_dispatcher` | `rtl/core_dispatcher.v`, `rtl/vertex_rom.v` | Verifies FSM transitions (IDLE/CLEAR -> FETCH/DISPATCH -> WAIT_CORES -> FRAME_DONE), confirming every edge `0 .. num_edges-1` is dispatched exactly once across `NUM_CORES` cores. |
| **8** | `tb/tb_memory_arbiter.v` | `memory_arbiter` | `rtl/memory_arbiter.v` | Tests concurrent write requests from 4 and 8 cores targeting both distinct banks (parallel single-cycle grant) and identical banks (round-robin fairness with zero starvation and zero lost writes). |
| **9** | `tb/tb_framebuffer_bram.v` | `framebuffer_bram` | `rtl/framebuffer_bram.v` | Verifies 4-bank address interleaving (`bank = {y[0], x[0]}` or `x[1:0]`), concurrent multi-bank Port A writes, Port B continuous VGA readouts, and double-buffer/clear functionality. |
| **10** | `tb/tb_vga_controller.v` | `vga_controller` | `rtl/vga_controller.v` | Simulates a full 800x525 frame (420,000 pixel clocks), verifying exact `hsync` pulse width (96 px), `vsync` pulse width (2 lines), active area (640x480 = 307,200 active cycles), blanking intervals (RGB = 0 when blanked), and `frame_done` strobe. |
| **11** | `tb/tb_top.v` | `top` | All 11 `rtl/*.v` files | Full-system integration test for both `NUM_CORES = 4` and `NUM_CORES = 8`: verifies end-to-end rendering of 3D wireframe models into `framebuffer_bram`, non-zero active VGA RGB pixel output, and geometric wireframe integrity. |

---

## 5. Prospective Verification Criteria & Decision Rules

To prevent post-hoc rationalization, the design is judged against the following **pre-registered pass/fail rules**:

1. **Zero Compilation or Lint Warnings (`iverilog -g2012 -Wall`):**
   - *Rule:* Every individual testbench compile (`tb/tb_<module>.v` + required RTL) and full system compile must return exit code `0` with **zero warnings** (no implicit nets, no width mismatches, no dangling ports).
2. **Strict Zero-Multiplier Datapath Verification:**
   - *Rule:* Static inspection of `rtl/cordic_rotator.v`, `rtl/depth_projector.v`, `rtl/line_rasterizer.v`, and `rtl/compute_core.v` must confirm **zero** instances of hardware multiplication (`*`) or division (`/`, `%`) on signal operands. All rotations and projections must be performed via bit-shifts (`<<<`, `>>>`, `<<`, `>>`) and additions/subtractions.
3. **16-Bit Q8.8 Fixed-Point Fidelity:**
   - *Rule:* All 3D coordinates are represented as signed 16-bit Q8.8 values (`1` sign bit, `7` integer bits, `8` fractional bits; `1.0 = 16'sh0100`). `tb_cordic_rotator` must verify that rotating canonical basis vectors by known angles matches analytical trigonometry within $\le 4$ LSBs ($\approx 0.0156$ units) across all 3 axes.
4. **Lossless Multi-Core Arbitration Under Full Contention:**
   - *Rule:* When all `NUM_CORES` (both `4` and `8`) issue simultaneous pixel writes to the same BRAM bank over $N$ consecutive cycles, `tb_memory_arbiter` must confirm that every core receives a grant within $\le \text{NUM\_CORES}$ cycles and **100% of requested pixels** are written to memory without overwrite loss or deadlock.
5. **Cycle-Exact VESA 640x480 @ 60 Hz Timing:**
   - *Rule:* `tb_vga_controller` must verify across a complete 420,000-pixel-clock frame:
     - Horizontal total = `800` clocks (`640` active, `16` front porch, `96` low `hsync`, `48` back porch).
     - Vertical total = `525` lines (`480` active, `10` front porch, `2` low `vsync`, `33` back porch).
     - RGB outputs are strictly `0` during all horizontal and vertical blanking intervals.
6. **Parameterized 4-Core and 8-Core System Equivalence:**
   - *Rule:* `tb_top` must verify that `top #(.NUM_CORES(4))` and `top #(.NUM_CORES(8))` both complete full-frame 3D wireframe rendering within a single 60 Hz VGA frame budget and produce identical pixel coordinates in the framebuffer for the same model and rotation angle.

---

## 6. Threats to Validity & Hardware Readiness Controls

- **Threat 1: Write Stalls Dropping Pixels in `line_rasterizer`**
  - *Control:* `line_rasterizer` must hold its current `(x, y)` state and Bresenham error accumulator frozen whenever `pixel_valid && !pixel_ready` (arbiter stall), advancing only on an acknowledged write (`pixel_ready / grant`). Tested explicitly in `tb_line_rasterizer.v` and `tb_memory_arbiter.v`.
- **Threat 2: Read-During-Write Tearing or Bank Conflicts on VGA Scanout**
  - *Control:* `framebuffer_bram` uses true dual-port synchronous BRAM semantics across 4 interleaved banks (`Port A` for arbitrated writes/clears, `Port B` dedicated continuously to VGA scanout), ensuring zero-latency VGA reads regardless of compute core write traffic.
- **Threat 3: Overflow/Underflow in Perspective Projection**
  - *Control:* `depth_projector` clamps minimum $Z$ depth to a safe positive camera offset before reciprocal scaling and clamps projected 2D `(px, py)` coordinates to `[0, 639]` and `[0, 479]`.

---

## 7. Methodological Sign-Off Statement

> **Verification & Experimental Design Sign-Off — Quintus (`quintus-prime`)**  
> I have reviewed the system architecture slides (`page_01.jpg`–`page_08.jpg`) and pre-registered the complete 4-phase work breakdown, the strict bottom-up build order for all 11 RTL modules (`rtl/clock_gen.v` through `rtl/top.v`), and the corresponding 11 self-checking testbenches (`tb/tb_clock_gen.v` through `tb/tb_top.v`).  
>  
> Every module has a falsifiable testbench contract, prospective numerical and cycle-accurate pass/fail thresholds, and explicit controls against arithmetic overflow, bus starvation, and VGA timing drift. No module may be marked complete until its standalone testbench and top-level integration compile with zero warnings under `iverilog -g2012 -Wall` and pass 100% of self-checking assertions across both 4-core and 8-core configurations.
>
> **Signed:** *Quintus (`quintus-prime`), Research Methodologist*  
> **Date:** *2026-11-05*
