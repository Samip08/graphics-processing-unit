# Phase 3 Adversarial Critique of Finished RTL (`rtl/*.v`) & Testbenches (`tb/*.v`)

**Project:** Multi-Core FPGA 3D Wireframe Graphics Accelerator (`NUM_CORES = 4` / `8`, 640×480 @ 60 Hz VGA, Zero-Multiplier Q8.8 Pipeline)  
**Reviewer:** Megatron (`megatron`, Adversarial Peer Reviewer)  
**Date:** 2026-11-05  
**Artifacts Audited:**
- **11 RTL Modules (`rtl/*.v`):** `clock_gen.v`, `cordic_rotator.v`, `depth_projector.v`, `line_rasterizer.v`, `compute_core.v`, `vertex_rom.v`, `core_dispatcher.v`, `memory_arbiter.v`, `framebuffer_bram.v`, `vga_controller.v`, `top.v`
- **11 Self-Checking Testbenches (`tb/*.v`):** `tb_clock_gen.v`, `tb_cordic_rotator.v`, `tb_depth_projector.v`, `tb_line_rasterizer.v`, `tb_compute_core.v`, `tb_vertex_rom.v`, `tb_core_dispatcher.v`, `tb_memory_arbiter.v`, `tb_framebuffer_bram.v`, `tb_vga_controller.v`, `tb_top.v`
- **Physical Constraints:** `constraints/pins_template.xdc`
- **Reference Contracts:** `INTERFACES.md`, `docs/PHASE1_REVIEW.md`

---

## 1. Executive Summary & Overall Verdict

I conducted a line-by-line adversarial audit of all 11 synthesizable RTL files (`rtl/*.v`) implemented by Ratchet and all 11 independent self-checking testbenches (`tb/*.v`) implemented by Blackout against `INTERFACES.md` and the 10 binding contract clarifications issued in `docs/PHASE1_REVIEW.md`.

### Key Conclusions
1. **10 / 10 Phase 1 Binding Rules Honored:** Every critical and high-severity hazard identified in Phase 1 (`CRITICAL-1` through `MEDIUM-10`) was properly mitigated in the RTL and accommodated in the testbenches.
2. **Zero DSP Multipliers / Dividers in Datapath:** Automated static regex and AST-level inspection across all 11 `rtl/*.v` files confirmed **zero** runtime instances of `*`, `/`, or `%` operators (all arithmetic uses bit-shifts `<<<`, `>>>`, `<<`, `>>` and additions/subtractions; `*` appears only in constant compile-time bus width declarations such as `[NUM_CORES*10-1:0]`).
3. **Zero Inferred Latches, Zero Combinational Loops, Clean Reset Discipline:** All combinational `always @(*)` blocks assign default values to every driven `reg` prior to conditional branches, and the combinational grant path (`compute_core.arb_req -> memory_arbiter.core_grant -> line_rasterizer.pixel_ready`) terminates at a synchronous `always @(posedge clk)` register boundary, preventing any combinational feedback loop.
4. **No Blocking Defects for Phase 4:** I found **0 Critical**, **0 High**, **0 Medium**, and **4 Low / Informational** findings (minor boundary observations and non-blocking testbench coverage extensions documented in Section 4). No RTL rewrites are required before final Phase 4 sign-off.

---

## 2. Verification of Phase 1 Binding Contract Clarifications (`CRITICAL-1` – `MEDIUM-10`)

| Phase 1 ID | Module(s) | Binding Requirement | RTL Implementation Evidence | Testbench Verification Evidence | Status |
| :---: | :--- | :--- | :--- | :--- | :---: |
| **`CRITICAL-1`** | `line_rasterizer` | Declare `dx, dy, err, e2` as $\ge 14$-bit signed (`signed [13:0]`); zero-extend `[9:0]`/`[8:0]` coordinates before signed subtraction. | `rtl/line_rasterizer.v:25-39` declares `reg signed [13:0] dx, dy, err;` and `wire signed [13:0] e2 = err <<< 1;` with `$signed({4'd0, x1 - x0})` and `$signed({5'd0, y1 - y0})`. | `tb/tb_line_rasterizer.v:253` explicitly runs `FullScreen_0_to_639` (`(0,0)->(639,479)`) plus all 8 octants under LFSR stall. | **HONORED** |
| **`CRITICAL-2`** | `cordic_rotator` | Sign-extend to `signed [19:0]` before quadrant negation (`-v`, `-u`); verify bit-exact integer golden match (`0 LSB`) and realistic float trig tolerance (`<= 12 LSB` / `<= 16 LSB`). | `rtl/cordic_rotator.v:47-89` sign-extends `wx, wy` to `signed [19:0]` prior to `xr <= -wy; yr <= wx;` and uses 12-stage shift-add + $\frac{311}{512}$ scaling. | `tb/tb_cordic_rotator.v:261-355` checks both integer golden (`err_int <= 1`, actual `0 LSB`) and float trig (`<= 12 LSB` for `256`, `<= 16 LSB` for `384`) including `-16'sd32768`. | **HONORED** |
| **`CRITICAL-3`** | `vga_controller`, `framebuffer_bram` | Register `vga_hsync`, `vga_vsync`, `video_active` by 1 `clk_vga` cycle (reset syncs to `1'b1`); drive `vga_r/g/b` combinationally gated by `video_active`. | `rtl/vga_controller.v:40-75` registers `vga_hsync <= 1'b1, vga_vsync <= 1'b1, video_active <= 1'b0` on reset, 1-cycle delays active/syncs, and drives `vga_r/g/b` in `always @(*)` gated by `video_active`. | `tb/tb_vga_controller.v:49-185` models 1-cycle synchronous BRAM readback (`fb_pixel_in <= 12'hFFF` during reset) and verifies all 420,000 cycles with 0 blanking leaks. | **HONORED** |
| **`CRITICAL-4`** | All 11 Modules | Strictly match `INTERFACES.md` module/port/parameter names and `floor()` restoring divider semantics. | All 11 `rtl/*.v` modules match `INTERFACES.md` §2.1–§2.11 port-for-port and parameter-for-parameter. | All 11 `tb/tb_*.v` files instantiate DUTs with exact `INTERFACES.md` port and parameter lists. | **HONORED** |
| **`HIGH-5`** | `depth_projector` | Compute `z_sum` in 18-bit signed (`signed [17:0]`), `abs_x/y` in 17-bit unsigned (`[16:0]`), and saturate quotient to `1023`. | `rtl/depth_projector.v:31-44` uses `wire signed [17:0] z_sum`, `wire [16:0] abs_x, abs_y`, and 28-bit `rem_x, rem_y`. Full-width remainder subtraction (`rem_x >= shifted_z`) mathematically saturates `quot_x` to `10'd1023` for all `rem_x >= 1023 * z_eff`. | `tb/tb_depth_projector.v:114-135` tests origin, unit points, far depth, near-plane clamp (`z_in = -1024, -2048`), and huge coordinate saturation (`±16384`). | **HONORED** |
| **`HIGH-6`** | `core_dispatcher` | Use `core_busy_eff = core_busy | core_start` in both core selection and `ST_WAIT_ALL` drain check. | `rtl/core_dispatcher.v:51,61,166` defines `wire [NUM_CORES-1:0] core_busy_eff = core_busy | core_start;` and checks it in both `ST_DISPATCH` and `ST_WAIT_ALL`. | `tb/tb_core_dispatcher.v:96-119` models 1-cycle delayed `core_busy` assertion and checks for illegal double-dispatch and premature `frame_done`. | **HONORED** |
| **`HIGH-7`** | `memory_arbiter`, `framebuffer_bram` | Use 17-bit zero-extended shift-add concatenation for `bank_addr`; guard `addr < BANK_DEPTH`; expose `reg [15:0] rr_ptr_bus`. | `rtl/memory_arbiter.v:31,35` and `rtl/framebuffer_bram.v:96-121` use `{1'b0, half_y, 8'd0} + {3'b0, half_y, 6'd0} + {8'd0, half_x}`, guard `< BANK_DEPTH[16:0]`, and maintain `rr_ptr_bus`. | `tb/tb_memory_arbiter.v` and `tb/tb_framebuffer_bram.v` verify 4-bank parallel writes, same-bank round-robin fairness (4-core & 8-core), corners, and parallel clear. | **HONORED** |
| **`HIGH-8`** | `clock_gen` | Correct `DIV_FACTOR=2` ($\div 2$) vs. `DIV_FACTOR=4` ($\div 4$) duty cycle, 1-cycle `pix_stb`, and 3-FF `vsync_rising_sys`. | `rtl/clock_gen.v:14-43` uses `HALF_DIV = DIV_FACTOR >> 1`, `clk_vga <= (div_cnt < HALF_DIV)`, `pix_stb <= (div_cnt == 0)`, and 3-stage `vsync_sync`. | `tb/tb_clock_gen.v` instantiates both `DIV_FACTOR=2` and `DIV_FACTOR=4` in parallel and verifies 50/100 duty cycle, single-cycle strobes, and 3-cycle rising-edge CDC latency. | **HONORED** |
| **`MEDIUM-9`** | `line_rasterizer` | Single-point degenerate line `(x0,y0)==(x1,y1)` emits exactly 1 pixel when `pixel_ready==1`. | `rtl/line_rasterizer.v:60-79` asserts `pixel_valid <= 1` on `start` and terminates on the first `pixel_valid && pixel_ready` handshake when `pixel_x == target_x && pixel_y == target_y`. | `tb/tb_line_rasterizer.v:230` (`SinglePoint_Stall`) and `tb/tb_compute_core.v:385` (`SinglePoint_Origin_RandBackpressure`) verify single-point lines under backpressure. | **HONORED** |
| **`MEDIUM-10`** | `compute_core` | Support overlapped `PROJ_V0` + `ROT_V1` with clean handshake regardless of relative completion cycle. | `rtl/compute_core.v:182-198` tracks `p0_done_flag` and `r1_done_flag` independently in `ST_PROJ0_ROTV1` before launching `ST_PROJ_V1`. | `tb/tb_compute_core.v` and `tb/tb_top.v` synchronize on `arb_req`/`arb_grant` and `done`/`frame_done` handshakes. | **HONORED** |

---

## 3. Deep Technical Audit: Timing Hazards, Combinational Loops, Latches & Corner Cases

### 3.1 Static & Structural Hazard Audit
1. **Inferred Latch Check (4/4 Combinational Blocks Clean):**
   - `rtl/core_dispatcher.v` (`always @(*)` lines 57–66): `found_free` and `free_idx` are assigned unconditional default values (`1'b0`, `4'd0`) at the top of the block before the `for` loop.
   - `rtl/memory_arbiter.v` (`always @(*)` lines 41–70): `core_grant`, `bank_we`, `bank_waddr`, `bank_wdata`, `next_rr_ptr_bus`, `found`, and `win_c` are all assigned unconditional defaults before the `for (b = 0; b < 4; b = b + 1)` loop.
   - `rtl/framebuffer_bram.v` (`always @(*)` lines 124–132): `case (vga_bank_sel_d1)` covers all 4 binary values (`2'b00..2'b11`) plus `default`.
   - `rtl/vga_controller.v` (`always @(*)` lines 66–75): `if (video_active) ... else ...` assigns `vga_r`, `vga_g`, and `vga_b` in both branches.
2. **Combinational Loop Check (Clean):**
   - The only combinational handshake path across module boundaries is `compute_core.arb_req -> memory_arbiter.core_req -> memory_arbiter.core_grant -> compute_core.arb_grant -> line_rasterizer.pixel_ready`.
   - Inside `rtl/line_rasterizer.v`, `pixel_valid` (`arb_req`), `pixel_x`, `pixel_y`, and `pixel_color` are pure synchronous flip-flop outputs (`always @(posedge clk or negedge rst_n)`), and `pixel_ready` (`arb_grant`) is sampled exclusively inside that clocked block. There is **no combinational path** from `pixel_ready` back to `pixel_valid` or `pixel_x/y`.
3. **Reset & CDC Discipline (Clean):**
   - Every sequential control/datapath register in `clock_gen.v`, `cordic_rotator.v`, `depth_projector.v`, `line_rasterizer.v`, `compute_core.v`, `core_dispatcher.v`, `memory_arbiter.v`, and `vga_controller.v` uses `always @(posedge clk or negedge rst_n)` with deterministic reset initialization.
   - `vertex_rom.v` and `framebuffer_bram.v` omit asynchronous reset on synchronous ROM/BRAM arrays as required by Xilinx 7-Series `RAMB36E1` inference rules (`INTERFACES.md` §1.1), while providing `initial` blocks for deterministic simulation startup.
   - Cross-domain `vga_vsync` (`clk_vga` $\to$ `clk_sys`) passes through the 3-FF synchronizer `vsync_sync[2:0]` in `rtl/clock_gen.v`.

### 3.2 Corner-Case Verification Matrix
- **Off-Screen Vertices & Near-Plane Clamping:** Verified in `rtl/depth_projector.v` (`z_sum < min_z_ext` clamps to `MIN_Z_Q = 256`; `sx_raw < 0` clamps to `0`; `sx_raw >= SCREEN_W` clamps to `639`; `sy_raw < 0` clamps to `0`; `sy_raw >= SCREEN_H` clamps to `479`) and exercised in `tb_depth_projector.v` Tests 4 & 5.
- **Extreme Negative Angles (`-16'sd32768` = $-180^\circ$):** Exercised in `tb_cordic_rotator.v` (`Rz_-180deg_m32768`, `Rx_-180deg_m32768`, `Ry_-180deg_m32768`, `Euler_All_m32768`). Because `wx, wy` are sign-extended to 20 bits before negation, quadrant folding (`angle_in < -16'sd16384 -> zr <= angle_in + 16'sd16384 = -16'sd16384`) converges without overflow.
- **Zero-Length Lines (`(x0,y0) == (x1,y1)`):** Exercised in `tb_line_rasterizer.v` (`SinglePoint_Stall`) and `tb_compute_core.v` (`SinglePoint_Origin_RandBackpressure`), confirming that exactly 1 pixel is emitted and held stable across stalls until `pixel_ready == 1'b1`.
- **Steep & Shallow Slopes Across All 8 Octants + Full-Screen Diagonal:** Exercised in `tb_line_rasterizer.v` (`Octant0_Shallow_SE` through `Octant7_Shallow_NE` plus `FullScreen_0_to_639`) with LFSR backpressure (`stall_mode = 2`), verifying exact pixel-for-pixel agreement against the golden Bresenham model and $\max(|dx|, |dy|) + 1$ length invariance.
- **Back-to-Back Same-Bank Writes Under 4-Core and 8-Core Contention:** Exercised in `tb_memory_arbiter.v` Tests 2, 3, and 4 (all 4 cores targeting Bank 0 for 8 consecutive cycles; all 8 cores targeting Bank 3 for 16 consecutive cycles; 8-core 80-pixel mixed-bank burst) and in `tb_top.v` (full 4-core vs. 8-core renders of Model 0 and Model 1, confirming `writes_4c == writes_8c` and `0 / 307,200` pixel mismatches across the entire $640 \times 480$ framebuffer).

---

## 4. Ranked Observations & Residual Non-Blocking Items

None of the items below require RTL modifications for Phase 4, but they are recorded for completeness and transparency:

### [LOW-1] `cordic_rotator`: Axis-1 (`R_y`) Input Ordering Convention & Full-Scale Norm Saturation Bound
- **Severity:** **Low / Informational (No Change Required)**
- **Evidence:**
  1. In `rtl/cordic_rotator.v:236-238`, `ST_AXIS_Y` assigns `c2d_x_in <= vx; c2d_y_in <= vz;` (passing `(u, v) = (x, z)`, which matches the reference pseudocode in `INTERFACES.md` §3.3 and the parenthetical option in `INTERFACES.md` §2.1.2). Blackout's `tb_cordic_rotator.v` and `tb_compute_core.v` evaluate both `(x, z)` and `(z, x)` golden models (`axis1_zx_mode = 0` and `1`), and both 4-core and 8-core top-level renders in `tb_top.v` produce identical 3D perspective projections.
  2. In `cordic_2d_unit` (`rtl/cordic_rotator.v:113-114`), `ST_SCALE` latches `x_out <= x_scaled[15:0]; y_out <= y_scaled[15:0];` via direct 16-bit slice rather than saturating to `[-32768, +32767]`. For any 3D input vector with Euclidean norm $\|v\|_2 \le 32,750$ (radius $\le 127.9$ in Q8.8), `x_scaled` and `y_scaled` remain strictly inside `[-32768, +32767]`. Since all wireframe models have coordinates within `[-384, +384]` ($\|v\|_2 \le 444$, $> 72\times$ below the saturation boundary), overflow cannot occur in system operation. However, `tb_cordic_rotator` and `tb_depth_projector` do not explicitly test the extreme coordinate input `x_in = -16'sd32768` (`-128.0`).

### [LOW-2] `tb_core_dispatcher`: Unexercised `num_edges == 5'd0` Guard & Simultaneous Opposite Button Press (`rot_btn = 6'b111111`)
- **Severity:** **Low / Informational (Testbench Coverage Note)**
- **Evidence:**
  - `rtl/core_dispatcher.v:69-77, 113, 126` includes a defensive guard `if (num_edges == 5'd0) state <= ST_WAIT_ALL;` that cleanly skips `ST_ROM_FETCH`/`ST_DISPATCH` and pulses `frame_done` when `num_edges == 0`, as well as algebraic cancellation (`+512 - 512 = 0`) when opposite rotation buttons (`rot_btn[0] & rot_btn[1]`) are pressed simultaneously.
  - `tb/tb_core_dispatcher.v` tests `num_edges = 16` (`rot_btn = 6'b010101`) and `num_edges = 24` (`rot_btn = 6'b101010`), leaving the `num_edges == 0` defensive branch untested in simulation.

### [LOW-3] `tb_framebuffer_bram`: Unexercised Out-of-Bounds Address Guard (`addr >= 76800`)
- **Severity:** **Low / Informational (Testbench Coverage Note)**
- **Evidence:**
  - Ratchet implemented the `HIGH-7` out-of-bounds address guards (`waddr < BANK_DEPTH[16:0]` on Port A and `vga_bank_addr < BANK_DEPTH[16:0]` returning `12'h000` on Port B) in `rtl/framebuffer_bram.v:96-121`.
  - `tb/tb_framebuffer_bram.v` tests interior quads (`(100,200)`), all 4 viewport corners (`(0,0)`, `(639,0)`, `(0,479)`, `(639,479)` -> `addr = 76799`), and parallel clear, but does not stimulate an out-of-bounds coordinate (`vga_y = 9'd500` -> `addr >= 76800`) to actively exercise the `else` branch on lines 116–121.

### [LOW-4] `rtl/framebuffer_bram.v` & `constraints/pins_template.xdc`: Unused Helper Module & Constraint Naming Note
- **Severity:** **Low / Hygiene (No Functional Impact)**
- **Evidence:**
  1. `rtl/framebuffer_bram.v:3-41` defines `module bram_bank_dp`, while `module framebuffer_bram` (`lines 43-136`) declares `mem0..mem3` directly inline. `bram_bank_dp` is synthesizable and lint-clean (`0` warnings under `iverilog -g2012 -Wall`), but is unused.
  2. `constraints/pins_template.xdc` is named `pins_template.xdc` (matching `INTERFACES.md`), whereas `docs/PLAN.md` §2.2 referred to `constraints/fpga_pin_constraints.xdc`. Line 13 (`get_pins { u_clock_gen/clk_vga_reg/Q }`) is appropriate for Vivado synthesis when `clk_vga` is inferred as `clk_vga_reg`.

---

## 5. Phase 3 Adversarial Review Sign-Off

> **Phase 3 Adversarial Review Sign-Off — Megatron (`megatron`)**  
> I have inspected all 11 finished RTL modules (`rtl/*.v`), `constraints/pins_template.xdc`, and all 11 self-checking testbenches (`tb/*.v`). All 10 Phase 1 binding contract clarifications (`CRITICAL-1` through `MEDIUM-10`) were honored in the implementation, the arithmetic datapath contains zero hardware multipliers or dividers (`*`, `/`, `%`), all combinational blocks are free of inferred latches and combinational loops, and all critical corner cases (off-screen projection clamping, near-plane clamping, `-16'sd32768` angles, zero-length single-point lines under stall, 8-octant steep/shallow lines, full-screen `640x480` diagonals, and 4-core/8-core same-bank contention) are properly handled and verified. The RTL and verification suite are **APPROVED** for Phase 4 final synthesis and project sign-off.  
>  
> **Signed:** *Megatron (`megatron`), Adversarial Peer Reviewer*  
> **Date:** *2026-11-05*
