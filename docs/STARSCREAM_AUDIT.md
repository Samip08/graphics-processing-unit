# Phase 3 Specification, CDC, Reset & Zero-Multiplier Audit (`docs/STARSCREAM_AUDIT.md`)

**Auditor:** Starscream (`starscream`) — Evaluation & Specification Compliance Auditor  
**Date:** 2026-11-05  
**Scope:** All 11 synthesizable Verilog-2012 RTL modules (`rtl/*.v`), `constraints/pins_template.xdc`, and formal architectural contract `INTERFACES.md` (with cross-checks against `docs/PLAN.md` and `docs/BUDGET_ANALYSIS.md`).  
**Audit Verdict:** **PASS — 0 DEFECTS FOUND**

---

## 1. Executive Summary

I audited all 11 RTL modules in `rtl/` (`clock_gen.v`, `cordic_rotator.v`, `depth_projector.v`, `line_rasterizer.v`, `compute_core.v`, `vertex_rom.v`, `core_dispatcher.v`, `memory_arbiter.v`, `framebuffer_bram.v`, `vga_controller.v`, and `top.v`) and `constraints/pins_template.xdc` against the frozen architectural specification (`INTERFACES.md`, `docs/PLAN.md`, and `docs/BUDGET_ANALYSIS.md`).

| Audit Dimension | Requirement | Result | Defects |
| :--- | :--- | :--- | :---: |
| **1. Specification Compliance** | Exact parameter defaults, port signatures, fixed-point formats (Q8.8 & 16-bit BAM), and cycle/FSM semantics across all 11 modules | **11 / 11 Compliant** | **0** |
| **2. Clock Domain Crossing (CDC)** | Dual-port BRAM isolation (`clk_sys` Write Port A vs. `clk_vga` Read Port B) + 3-FF `vsync_sync[2:0]` synchronizer for `vsync_rising_sys` + XDC false-path constraints | **Verified Safe** | **0** |
| **3. Reset Polarity & Latch Audit** | Active-low asynchronous reset (`always @(posedge clk or negedge rst_n)`) on all sequential control/datapath registers; zero unintended latches in `always @(*)` blocks | **100% Covered** | **0** |
| **4. Zero-Multiplier / Zero-Divider Datapath** | Zero hardware DSP multipliers (`*`) and zero synthesis dividers (`/`, `%`) in runtime datapath logic; all `*` usages strictly compile-time parameter/genvar width or slice expressions | **0 DSPs / 0 Dividers** | **0** |
| **5. Port Width & Connectivity Audit** | Exact bit-width and signedness match on every top-level port (`top.v`), XDC pin constraint (`constraints/pins_template.xdc`), and sub-module instantiation | **100% Matched** | **0** |

---

## 2. Module-by-Module Specification Compliance Audit

### 2.1 `clock_gen` (`rtl/clock_gen.v`)
- **Parameters & Ports:** `DIV_FACTOR = 2` (default); inputs `clk_sys` (1b), `rst_n` (1b), `vga_vsync_async` (1b); outputs `clk_vga` (1b `reg`), `pix_stb` (1b `reg`), `vsync_rising_sys` (1b `reg`). Exact match with `INTERFACES.md` §2.10.
- **Functional Behavior:**
  - `HALF_DIV = (DIV_FACTOR >= 2) ? (DIV_FACTOR >> 1) : 1`.
  - For `DIV_FACTOR = 2`, `div_cnt` toggles `0 -> 1 -> 0`, driving a 50% duty-cycle 25 MHz `clk_vga` from a 50 MHz `clk_sys` and pulsing `pix_stb` high for 1 `clk_sys` cycle when `div_cnt == 16'd0`.
  - Includes bypass protection for `DIV_FACTOR <= 1` (`clk_vga <= 1'b1`, `pix_stb <= 1'b1`).
  - Implements a 3-FF synchronizer `vsync_sync[2:0]` on `vga_vsync_async` and generates a 1-cycle rising-edge pulse `vsync_rising_sys <= (vsync_sync[1] && !vsync_sync[2])` in the `clk_sys` domain.

### 2.2 `cordic_rotator` & `cordic_2d_unit` (`rtl/cordic_rotator.v`)
- **Parameters & Ports:** `STAGES = 12` (default); inputs `clk` (1b), `rst_n` (1b), `start` (1b), signed `[15:0]` coordinates `x_in, y_in, z_in` (Q8.8) and angles `angle_x, angle_y, angle_z` (16-bit BAM); outputs signed `[15:0]` `x_out, y_out, z_out` (`reg`), `busy` (1b `reg`), `done` (1b `reg`). Exact match with `INTERFACES.md` §2.1.
- **Functional Behavior:**
  - **Quadrant Folding (`cordic_2d_unit`):** Maps any 16-bit BAM angle into $[-\pi/2, +\pi/2]$ (`[-16384, +16384]`):
    - `angle_in > 16'sd16384`: `xr <= -wy`, `yr <= wx`, `zr <= angle_in - 16'sd16384` ($+90^\circ$ pre-rotation).
    - `angle_in < -16'sd16384`: `xr <= wy`, `yr <= -wx`, `zr <= angle_in + 16'sd16384` ($-90^\circ$ pre-rotation).
    - Otherwise: `xr <= wx`, `yr <= wy`, `zr <= angle_in`.
  - **20-bit Internal Guard Datapath:** `xr, yr` are `signed [19:0]` (4 MSB guard bits over Q8.8 `signed [15:0]`), preventing overflow across worst-case 3D vector norms ($\sqrt{3} \times 1.64676 \approx 2.852$).
  - **12-Entry Arctangent LUT:** Matches `INTERFACES.md` §2.1 (`8192, 4836, 2555, 1297, 651, 326, 163, 81, 41, 20, 10, 5`).
  - **Multiplierless Gain Compensation:** `x_scaled = (xr >>> 1) + (xr >>> 4) + (xr >>> 5) + (xr >>> 6) - (xr >>> 9)` implements $K_{12} = 0.5 + 0.0625 + 0.03125 + 0.015625 - 0.001953125 = 0.607421875$ (error $< 0.03\%$ vs. $0.607252935$).
  - **3-Axis Sequential Rotation:** Executes X-axis rotation on `(vy, vz)` by `angle_x`, Y-axis rotation on `(vx, vz)` by `angle_y`, and Z-axis rotation on `(vx, vy)` by `angle_z`. Total latency = $3 \times 14 = 42$ cycles.

### 2.3 `depth_projector` (`rtl/depth_projector.v`)
- **Parameters & Ports:** `SCREEN_W = 640`, `SCREEN_H = 480`, `CENTER_X = 320`, `CENTER_Y = 240`, `CAM_DIST_Q = 16'sd1024`, `MIN_Z_Q = 16'sd256`, `FOCAL_SHIFT = 9`; inputs `clk, rst_n, start`, `signed [15:0] x_in, y_in, z_in`; outputs `screen_x [9:0]`, `screen_y [8:0]`, `busy`, `done`. Exact match with `INTERFACES.md` §2.2.
- **Functional Behavior:**
  - **Overflow-Safe Depth Clamp:** Computes 18-bit signed `z_sum = $signed({{2{CAM_DIST_Q[15]}}, CAM_DIST_Q}) + $signed({{2{z_in[15]}}, z_in})` and clamps to `MIN_Z_Q` (`16'sd256`) when `z_sum < min_z_ext`, storing 17-bit unsigned positive `z_eff_reg`.
  - **17-Bit Absolute Numerator:** Extends `x_in, y_in` to 17-bit signed `x_ext, y_ext` before negation so `-16'sd32768` (`16'h8000`) negates cleanly to `+32768` without 16-bit two's-complement wrap-around.
  - **10-Cycle Dual-Channel Restoring Divider:** Initializes 28-bit `rem_x <= ({11'd0, abs_x} << FOCAL_SHIFT)` and `rem_y <= ({11'd0, abs_y} << FOCAL_SHIFT)` (`bit_idx <= 4'd9` down to `4'd0`), comparing against `shifted_z = ({11'd0, z_eff_reg} << bit_idx)` each cycle.
  - **Screen Offset & Clamping (`ST_CLAMP`):** Applies sign-aware offsets (`sx_raw = CENTER_X +/- quot_x`, `sy_raw = CENTER_Y -/+ quot_y`) and clamps `screen_x` to `[0, 639]` (`[9:0]`) and `screen_y` to `[0, 479]` (`[8:0]`). Total latency = 12 cycles.

### 2.4 `line_rasterizer` (`rtl/line_rasterizer.v`)
- **Parameters & Ports:** `COLOR_W = 12`; inputs `clk, rst_n, start`, `x0 [9:0]`, `y0 [8:0]`, `x1 [9:0]`, `y1 [8:0]`, `color_in [COLOR_W-1:0]`, `pixel_ready`; outputs `pixel_x [9:0]`, `pixel_y [8:0]`, `pixel_color [COLOR_W-1:0]`, `pixel_valid`, `busy`, `done`. Exact match with `INTERFACES.md` §2.3.
- **Functional Behavior:**
  - Uses 14-bit signed registers `dx, dy, err` (`signed [13:0]`), preventing overflow when computing `e2 = err <<< 1` across full-screen diagonals (`640 x 480`).
  - Implements single-cycle stall-aware handshake: advances `(pixel_x, pixel_y, err)` only when `pixel_valid && pixel_ready`; holds outputs stable while `pixel_ready == 1'b0`.
  - Terminates cleanly on `(pixel_x == target_x) && (pixel_y == target_y)` when `pixel_valid && pixel_ready`, deasserting `pixel_valid <= 1'b0`, `busy <= 1'b0`, and pulsing `done <= 1'b1`.

### 2.5 `compute_core` (`rtl/compute_core.v`)
- **Parameters & Ports:** `COLOR_W = 12`, `CORDIC_STAGES = 12`, `SCREEN_W = 640`, `SCREEN_H = 480`; inputs `clk, rst_n, start`, `v0_x..v1_z`, `edge_color`, `angle_x..angle_z`, `arb_grant`; outputs `arb_req`, `pixel_x [9:0]`, `pixel_y [8:0]`, `pixel_color [COLOR_W-1:0]`, `busy`, `done`. Exact match with `INTERFACES.md` §2.4.
- **Functional Behavior:**
  - 5-state FSM (`ST_IDLE`, `ST_ROT_V0`, `ST_PROJ0_ROTV1`, `ST_PROJ_V1`, `ST_RASTER`) overlaps `v0` perspective projection (12 cycles) with `v1` 3-axis CORDIC rotation (42 cycles) using completion flags `p0_done_flag` and `r1_done_flag`, saving 12 cycles per edge (96-cycle geometry setup vs. 108 cycles sequential).

### 2.6 `vertex_rom` (`rtl/vertex_rom.v`)
- **Parameters & Ports:** `COLOR_W = 12`; inputs `clk`, `model_sel`, `edge_idx [4:0]`; outputs `num_edges [4:0]`, `v0_x..v1_z` (`signed [15:0] reg`), `edge_color [COLOR_W-1:0]` (`reg`). Exact match with `INTERFACES.md` §2.5.
- **Functional Behavior:**
  - Combinational `num_edges = (model_sel == 1'b0) ? 5'd16 : 5'd24`.
  - 1-cycle synchronous registered lookup (`always @(posedge clk)`) matching all 16 edges of Model 0 (3D Pyramid-Topped Cube, colors `12'h0FF`, `12'hF0F`, `12'hFF0`, `12'h0F0`) and all 24 edges of Model 1 (3D Compound Octahedron-Cube Star, colors `12'hF80`, `12'hF08`, `12'h0F8`, `12'hFFF`, `12'h8CF`, `12'hFF8`), plus safe zero default branches.

### 2.7 `core_dispatcher` (`rtl/core_dispatcher.v`)
- **Parameters & Ports:** `NUM_CORES = 4`, `COLOR_W = 12`, `BANK_DEPTH = 76800`; all 34 ports match `INTERFACES.md` §2.6 in name, direction, signedness, and bit width.
- **Functional Behavior:**
  - Computes `core_busy_eff = core_busy | core_start` to prevent back-to-back double-dispatch to the same core before its registered `busy` flag rises on the next cycle.
  - Updates Euler angles (`angle_x, angle_y, angle_z`) on `render_trigger` in `ST_IDLE` using manual button steps (`+/- 16'sd512`) and auto-rotation increments (`+16'sd180`, `+16'sd310`, `+16'sd95`).
  - Sweeps `fb_clear_addr` across `0 .. BANK_DEPTH-1` (`76,800` cycles clearing 4 banks in parallel = `307,200` pixels) when `clear_en` is asserted.
  - Fetches each edge via 2-cycle `ST_ROM_FETCH -> ST_DISPATCH` handshake and waits in `ST_WAIT_ALL` until `core_busy_eff == 0` before pulsing `frame_done`.

### 2.8 `memory_arbiter` (`rtl/memory_arbiter.v`)
- **Parameters & Ports:** `NUM_CORES = 4`, `COLOR_W = 12`; inputs `clk, rst_n`, `core_req [NUM_CORES-1:0]`, `core_pixel_x [NUM_CORES*10-1:0]`, `core_pixel_y [NUM_CORES*9-1:0]`, `core_pixel_color [NUM_CORES*COLOR_W-1:0]`; outputs `core_grant [NUM_CORES-1:0]`, `bank_we [3:0]`, `bank_waddr [4*17-1:0]`, `bank_wdata [4*COLOR_W-1:0]`. Exact match with `INTERFACES.md` §2.7.
- **Functional Behavior:**
  - Maps `(px, py)` into 2D parity bank `cbank = {py[0], px[0]}` and 17-bit intra-bank offset `caddr = (py[8:1] << 8) + (py[8:1] << 6) + px[9:1]` ($320 \cdot \lfloor y/2 \rfloor + \lfloor x/2 \rfloor$).
  - Arbitrates all 4 banks independently in parallel per cycle using per-bank 4-bit round-robin pointers packed in `rr_ptr_bus[15:0]`.

### 2.9 `framebuffer_bram` & `bram_bank_dp` (`rtl/framebuffer_bram.v`)
- **Parameters & Ports:** `COLOR_W = 12`, `BANK_DEPTH = 76800`; inputs `clk_sys, clk_vga, clear_we, clear_addr [16:0], bank_we [3:0], bank_waddr [4*17-1:0], bank_wdata [4*COLOR_W-1:0], vga_x [9:0], vga_y [8:0]`; output `vga_pixel_data [COLOR_W-1:0]`. Exact match with `INTERFACES.md` §2.8.
- **Functional Behavior:**
  - Instantiates four `(* ram_style = "block" *)` 12-bit × 76,800 synchronous BRAM banks (`mem0..mem3`).
  - Write Port (`clk_sys`): `clear_we` overrides `bank_waddr` with `clear_addr` and writes `{COLOR_W{1'b0}}` across all 4 banks simultaneously.
  - Read Port (`clk_vga`): 1-cycle synchronous read into `dout0..dout3` with registered bank select `vga_bank_sel_d1 <= {vga_y[0], vga_x[0]}` driving the output multiplexer to `vga_pixel_data`.

### 2.10 `vga_controller` (`rtl/vga_controller.v`)
- **Ports:** `clk_vga, rst_n, fb_read_x [9:0], fb_read_y [8:0], fb_pixel_in [11:0], vga_hsync, vga_vsync, vga_r [3:0], vga_g [3:0], vga_b [3:0], video_active, frame_tick`. Exact match with `INTERFACES.md` §2.9.
- **Functional Behavior:**
  - VESA 640×480 @ 60 Hz timing: `H_TOTAL = 800` (`640` active, `16` FP, `96` sync low, `48` BP), `V_TOTAL = 525` (`480` active, `10` FP, `2` sync low, `33` BP).
  - Drives combinational `fb_read_x` / `fb_read_y` from `h_cnt` / `v_cnt` and registers `vga_hsync`, `vga_vsync`, and `video_active` by 1 `clk_vga` cycle so they align cleanly with the 1-cycle synchronous BRAM read latency on `fb_pixel_in`.
  - Strict blanking clamp: when `video_active == 1'b0`, `vga_r = 4'h0`, `vga_g = 4'h0`, `vga_b = 4'h0`.
  - Pulses `frame_tick` for 1 `clk_vga` cycle at `(h_cnt == 10'd0) && (v_cnt == 10'd480)`.

### 2.11 `top` (`rtl/top.v`)
- **Parameters & Ports:** `NUM_CORES = 4`, `COLOR_W = 12`, `CORDIC_STAGES = 12`, `CLK_DIV = 2`, `BANK_DEPTH = 76800`, `INIT_ANGLE_X = 16'sd2048`, `INIT_ANGLE_Y = 16'sd4096`, `INIT_ANGLE_Z = 16'sd1024`; all 16 top-level ports match `INTERFACES.md` §2.11 and `constraints/pins_template.xdc`.

---

## 3. Clock Domain Crossing (CDC) Audit (`clk` / `clk_sys` ↔ `clk_vga`)

All signals crossing between the 50 MHz system clock domain (`clk` / `clk_sys`) and the 25 MHz VGA pixel clock domain (`clk_vga`) were traced and audited:

| Crossing Path | Source Domain | Destination Domain | CDC Mechanism | Audit Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **Pixel Framebuffer Data (`mem0..mem3`)** | `clk_sys` (Write Port A: `we0..we3`, `waddr0..waddr3`, `wdata0..wdata3`) | `clk_vga` (Read Port B: `vga_bank_addr`, `dout0..dout3`, `vga_bank_sel_d1`) | Simple Dual-Port Synchronous Block RAM (`(* ram_style = "block" *)`) with strictly separate `always @(posedge clk_sys)` write blocks and `always @(posedge clk_vga)` read blocks | **PASS** — Zero shared combinational logic across domains |
| **VSync Auto-Rotate Trigger (`vga_vsync` → `vsync_rising_sys`)** | `clk_vga` (`vga_controller.vga_vsync` single-bit registered output) | `clk_sys` (`clock_gen.vga_vsync_async` → `vsync_sync[2:0]` → `vsync_rising_sys`) | 3-stage flip-flop synchronizer (`vsync_sync <= {vsync_sync[1:0], vga_vsync_async}`) with rising-edge detector (`vsync_sync[1] && !vsync_sync[2]`) in `clock_gen.v:41-42` | **PASS** — Metastability-hardened 2-FF sync + 1-FF edge detect; pulse width of `vga_vsync` is $2 \times 800 = 1600$ `clk_vga` cycles ($3200$ `clk_sys` cycles), guaranteeing capture |
| **Generated Pixel Clock (`clk_vga`)** | `clk_sys` (`clock_gen.clk_vga`) | `clk_vga` clock tree | Synchronous divide-by-`DIV_FACTOR` register in `clock_gen.v:37`, constrained via `create_generated_clock` and bidirectional `set_false_path` in `constraints/pins_template.xdc:13-15` | **PASS** — Properly constrained in XDC |

**CDC Conclusion:** No multi-bit buses cross between `clk_sys` and `clk_vga` outside the dual-port BRAM arrays, and the single-bit control crossing (`vga_vsync`) is synchronized through a 3-FF chain in `clock_gen.v`.

---

## 4. Reset Polarity, Sequential Coverage & Latch Audit

### 4.1 Asynchronous Active-Low Reset (`rst_n`) Audit
Every sequential state/control/datapath `always` block across all RTL modules was inspected:

| Module | Sequential Block | Sensitivity List | Reset Condition | All `reg`s Reset? | Notes |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `clock_gen.v` | Lines 19–44 | `posedge clk_sys or negedge rst_n` | `if (!rst_n)` | **Yes (5/5)** | `div_cnt, clk_vga, pix_stb, vsync_sync, vsync_rising_sys` all reset to `0` |
| `cordic_rotator.v` (`cordic_2d_unit`) | Lines 56–122 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (9/9)** | `state, iter, xr, yr, zr, x_out, y_out, busy, done` all reset to `0` |
| `cordic_rotator.v` (`cordic_rotator`) | Lines 177–269 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (16/16)** | `state, vx, vy, vz, ax_reg, ay_reg, az_reg, c2d_start, c2d_x_in, c2d_y_in, c2d_ang_in, x_out, y_out, z_out, busy, done` all reset to `0` |
| `depth_projector.v` | Lines 51–127 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (13/13)** | `state, bit_idx, sign_x, sign_y, z_eff_reg, rem_x, rem_y, quot_x, quot_y, screen_x, screen_y, busy, done` all reset to `0` |
| `line_rasterizer.v` | Lines 41–90 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (13/13)** | `target_x, target_y, dx, dy, err, sx_pos, sy_pos, pixel_x, pixel_y, pixel_color, pixel_valid, busy, done` all reset to `0` |
| `compute_core.v` | Lines 117–225 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (25/25)** | All 25 internal/output registers reset deterministically |
| `vertex_rom.v` | Lines 39–97 | `posedge clk` | Synchronous ROM (`initial` + `default`) | **N/A (ROM)** | Standard FPGA synchronous ROM inference pattern (no async reset on BRAM/ROM output registers, per `INTERFACES.md` §2.5) |
| `core_dispatcher.v` | Lines 79–175 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (17/17)** | `angle_x/y/z` reset to `init_angle_x/y/z`; all other 14 registers reset to `0` |
| `memory_arbiter.v` | Lines 74–80 | `posedge clk or negedge rst_n` | `if (!rst_n)` | **Yes (1/1)** | `rr_ptr_bus <= 16'd0` |
| `framebuffer_bram.v` | Lines 26, 32, 96, 112 | `posedge clk_a/b`, `posedge clk_sys/vga` | Synchronous BRAM (`initial` + bounds check) | **N/A (BRAM)** | Required FPGA block RAM inference template (`(* ram_style = "block" *)` forbids async reset on RAM array/output regs) |
| `vga_controller.v` | Lines 40–64 | `posedge clk_vga or negedge rst_n` | `if (!rst_n)` | **Yes (6/6)** | `h_cnt, v_cnt, video_active, frame_tick` reset to `0`; active-low `vga_hsync, vga_vsync` reset to `1'b1` (inactive high) |

### 4.2 Combinational Block & Unintended Latch Audit
All 4 combinational `always @(*)` blocks in the RTL (`core_dispatcher.v:58`, `memory_arbiter.v:41`, `framebuffer_bram.v:127`, `vga_controller.v:66`) assign unconditional default values to every driven `reg` at block entry or cover all branches including `default` / `else`. **Zero unintended latches exist.**

---

## 5. Zero-Multiplier & Zero-Divider Datapath Audit

Every occurrence of `*` and `/` across all 11 RTL files (`rtl/*.v`) was extracted and classified:

1. **Division (`/`) and Modulo (`%`) Operators:**
   - **0 occurrences** anywhere in executable RTL across all 11 modules (`/` appears only in `` `timescale 1ns / 1ps `` and comments).
   - Perspective division in `rtl/depth_projector.v` is implemented exclusively via a 10-cycle shift-and-subtract restoring divider (`rem_x >= shifted_z`, `rem_x <= rem_x - shifted_z`).

2. **Multiplication (`*`) Operators:**
   - **`cordic_rotator.v`, `depth_projector.v`, `line_rasterizer.v`, `compute_core.v`, `vertex_rom.v`, `clock_gen.v`:** **0 occurrences** of `*` in any port, wire, or datapath expression.
   - **`core_dispatcher.v:58` and `vga_controller.v:66`:** `always @(*)` sensitivity list token only.
   - **`memory_arbiter.v`, `framebuffer_bram.v`, `top.v`:** Every `*` is strictly one of:
     - A Verilog attribute delimiter `(* ram_style = "block" *)` (`framebuffer_bram.v:16, 58-61`),
     - A sensitivity list `always @(*)` (`memory_arbiter.v:41`, `framebuffer_bram.v:127`),
     - A compile-time parameter width declaration (`[NUM_CORES*10-1:0]`, `[NUM_CORES*9-1:0]`, `[NUM_CORES*COLOR_W-1:0]`, `[4*17-1:0]`, `[4*COLOR_W-1:0]`, `[NUM_CORES*2-1:0]`, `[NUM_CORES*17-1:0]`), or
     - A compile-time loop/genvar bit-slice index (`[c*10 +: 10]`, `[b*17 +: 17]`, `[win_c*17 +: 17]`, `[0*17 +: 17] .. [3*17 +: 17]`, `[gi*10 +: 10]`).
   - Bank address calculation $320 \cdot \lfloor y/2 \rfloor + \lfloor x/2 \rfloor$ in both `memory_arbiter.v:31` and `framebuffer_bram.v:110` is implemented purely with bit shifts and additions:
     `{1'b0, half_y, 8'd0} + {3'b0, half_y, 6'd0} + {8'd0, half_x}`.

**Verdict:** **ZERO hardware DSP multipliers (`*`) and ZERO synthesis dividers (`/`)** are inferred anywhere in the accelerator datapath.

---

## 6. Top-Level (`top.v`), Sub-Module & XDC Port Width Audit

### 6.1 `top.v` External Ports vs. `INTERFACES.md` & `constraints/pins_template.xdc`

| Port Name | Direction | `top.v` Width | `INTERFACES.md` Width | `pins_template.xdc` Mapping | Status |
| :--- | :---: | :---: | :---: | :--- | :---: |
| `clk` | `input` | `1b` | `1b` | `clk` (50 MHz `sys_clk_pin`, 20.00 ns) | **Exact Match** |
| `rst_n` | `input` | `1b` | `1b` | `rst_n` | **Exact Match** |
| `btn_rot` | `input` | `[5:0]` (6b) | `[5:0]` (6b) | `btn_rot[0] .. btn_rot[5]` | **Exact Match** |
| `btn_render` | `input` | `1b` | `1b` | `btn_render` | **Exact Match** |
| `sw_auto_rot` | `input` | `1b` | `1b` | `sw_auto_rot` | **Exact Match** |
| `sw_model_sel` | `input` | `1b` | `1b` | `sw_model_sel` | **Exact Match** |
| `sw_clear_en` | `input` | `1b` | `1b` | `sw_clear_en` | **Exact Match** |
| `vga_hsync` | `output` | `1b` | `1b` | `vga_hsync` | **Exact Match** |
| `vga_vsync` | `output` | `1b` | `1b` | `vga_vsync` | **Exact Match** |
| `vga_r` | `output` | `[3:0]` (4b) | `[3:0]` (4b) | `vga_r[0] .. vga_r[3]` | **Exact Match** |
| `vga_g` | `output` | `[3:0]` (4b) | `[3:0]` (4b) | `vga_g[0] .. vga_g[3]` | **Exact Match** |
| `vga_b` | `output` | `[3:0]` (4b) | `[3:0]` (4b) | `vga_b[0] .. vga_b[3]` | **Exact Match** |
| `vga_video_active` | `output` | `1b` | `1b` | `vga_video_active` | **Exact Match** |
| `frame_busy` | `output` | `1b` | `1b` | `frame_busy` | **Exact Match** |
| `frame_done` | `output` | `1b` | `1b` | `frame_done` | **Exact Match** |
| `cores_active_led` | `output` | `[NUM_CORES-1:0]` | `[NUM_CORES-1:0]` | `cores_active_led[0..3]` (`[4..7]` template for 8-core) | **Exact Match** |

### 6.2 Internal Sub-Module Instantiations & Bus Width Audit
All internal hierarchies were checked for exact bit-width and signedness compatibility:
1. **`top.v` → `u_clock_gen` (`clock_gen`):** All 6 ports (`clk_sys, rst_n, vga_vsync_async, clk_vga, pix_stb, vsync_rising_sys`) are 1-bit wires. Exact match.
2. **`top.v` → `u_vertex_rom` (`vertex_rom`):** `edge_idx` (`[4:0]`), `num_edges` (`[4:0]`), `v0_x..v1_z` (`signed [15:0]`), `edge_color` (`[COLOR_W-1:0]` = 12b). Exact match.
3. **`top.v` → `u_core_dispatcher` (`core_dispatcher`):** All 34 ports match bit-for-bit (`rot_btn [5:0]`, `init_angle_x/y/z signed [15:0]`, `num_edges [4:0]`, `rom_edge_idx [4:0]`, `fb_clear_addr [16:0]`, `core_busy [NUM_CORES-1:0]`, `core_start [NUM_CORES-1:0]`, `dispatch_v0_x..v1_z signed [15:0]`, `dispatch_color [COLOR_W-1:0]`, `angle_x/y/z signed [15:0]`).
4. **`top.v` → `gen_cores[gi].u_compute_core` (`compute_core`):** Each generated core instance connects 1-bit slices `core_start[gi]`, `arb_grant[gi]`, `arb_req[gi]`, `core_busy[gi]`, `core_done[gi]`, 10-bit slice `core_pixel_x[gi*10 +: 10]`, 9-bit slice `core_pixel_y[gi*9 +: 9]`, and `COLOR_W`-bit slice `core_pixel_color[gi*COLOR_W +: COLOR_W]`. Exact match.
5. **`compute_core.v` → `u_rotator` (`cordic_rotator`), `u_projector` (`depth_projector`), `u_rasterizer` (`line_rasterizer`):** All internal wires (`signed [15:0]` coordinates/angles, `[9:0]` X, `[8:0]` Y, `[COLOR_W-1:0]` color, 1-bit handshakes) match port declarations across all 3 sub-modules and `cordic_rotator` → `u_cordic_2d` (`cordic_2d_unit`).
6. **`top.v` → `u_memory_arbiter` (`memory_arbiter`):** Packed buses `core_req [NUM_CORES-1:0]`, `core_pixel_x [NUM_CORES*10-1:0]`, `core_pixel_y [NUM_CORES*9-1:0]`, `core_pixel_color [NUM_CORES*COLOR_W-1:0]`, `core_grant [NUM_CORES-1:0]`, `bank_we [3:0]`, `bank_waddr [4*17-1:0]`, `bank_wdata [4*COLOR_W-1:0]` match identically on both ends.
7. **`top.v` → `u_framebuffer_bram` (`framebuffer_bram`) & `u_vga_controller` (`vga_controller`):** `clear_addr [16:0]`, `bank_we [3:0]`, `bank_waddr [4*17-1:0]`, `bank_wdata [4*COLOR_W-1:0]`, `vga_read_x [9:0]`, `vga_read_y [8:0]`, `vga_pixel_data [11:0]` (`COLOR_W = 12`) match identically.

---

## 7. Defect Log & Formal Auditor Sign-Off

- **Defects Found:** **0**

> **Formal Audit Sign-Off:** I have audited all 11 Verilog-2012 RTL modules (`rtl/*.v`), `constraints/pins_template.xdc`, and `INTERFACES.md`. Every module honors the architectural contract, CDC crossings between `clk_sys` and `clk_vga` are properly isolated via dual-port BRAM and a 3-FF `vsync_rising_sys` synchronizer, `rst_n` active-low asynchronous reset coverage is complete with zero unintended latches, all top-level and internal port bit widths match exactly, and the datapath infers zero hardware DSP multipliers (`*`) and zero synthesis dividers (`/`).
>
> — **Starscream** (`starscream`), Evaluation & Specification Compliance Auditor
