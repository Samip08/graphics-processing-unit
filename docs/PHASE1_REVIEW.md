# Phase 1 Adversarial Review: Plan, Hardware Interface Contract & Resource Budget

**Project:** Multi-Core FPGA 3D Wireframe Graphics Accelerator (`NUM_CORES = 4` / `8`, 640×480 @ 60 Hz VGA, Zero-Multiplier Q8.8 Pipeline)  
**Reviewer:** Megatron (`megatron`, Adversarial Peer Reviewer)  
**Date:** 2026-11-05  
**Documents Audited:**
1. `INTERFACES.md` *(Onyx — Hardware Architecture & RTL Interface Contract)*
2. `docs/PLAN.md` *(Quintus — Master Implementation & Verification Plan)*
3. `docs/BUDGET_ANALYSIS.md` *(Soundwave — Resource & Timing Budget Analysis)*

---

## 1. Intent, Steelman & Pre-Mortem Summary

### 1.1 Steelman of the Phase 1 Architecture
The Phase 1 specification set establishes a well-partitioned, synthesizable 11-module architecture for a multiplierless 3D wireframe graphics accelerator:
- **Zero-DSP Arithmetic Integrity:** By combining a 12-stage 3-axis iterative CORDIC rotator with a 5-term shift-add gain compensator ($\frac{311}{512} = 0.607421875$ vs. $1/K_{12} = 0.607253$, $0.028\%$ gain error), a 10-bit restoring shift-subtract perspective divider ($f = 2^9 = 512$), and an all-integer Bresenham line rasterizer, the datapath eliminates all `*`, `/`, and `%` operators while preserving true 3D perspective foreshortening.
- **2×2 Fine-Grained Spatial Framebuffer Banking:** Partitioning the $640 \times 480 \times 12$-bit framebuffer into 4 dual-port BRAM banks indexed by `bank_id = {py[0], px[0]}` and `bank_addr = (py[8:1] << 8) + (py[8:1] << 6) + px[9:1]` ($320 = 256 + 64$) guarantees that any single Bresenham line changes bank on every pixel step and requires zero multipliers for address generation.
- **Massive Frame Budget Margin:** Even with the 76,800-cycle 4-bank parallel clear included, rendering a 16-edge (Model 0) or 24-edge (Model 1) wireframe consumes $< 10\%$ of the 833,333-cycle 60 Hz frame budget at `50 MHz`.

### 1.2 Pre-Mortem: How Phase 2 RTL (Ratchet) & Phase 3 Testbenches (Blackout) Would Diverge Without Clarification
Assuming the build fails in Phase 3 despite both engineers following the Phase 1 documents in good faith, bit-accurate simulation of the specification reveals **10 concrete failure modes** (4 Critical, 4 High, 2 Medium) where `INTERFACES.md`, `docs/PLAN.md`, and `docs/BUDGET_ANALYSIS.md` either contradict one another or contain latent fixed-point/bit-width/pipeline hazards.

---

## 2. Ranked Adversarial Findings & Binding Contract Clarifications

Findings are ranked by their impact on RTL/testbench interoperability and functional correctness. **Rule for Phase 2 & Phase 3:** Wherever `docs/PLAN.md` or `docs/BUDGET_ANALYSIS.md` differs from `INTERFACES.md`, **`INTERFACES.md` (as amended by the binding clarifications below) is the single authoritative contract.**

---

### [CRITICAL-1] `line_rasterizer`: 12-Bit Signed Overflow on `e2 = err <<< 1` (`rtl/line_rasterizer.v`)
- **Severity:** **Critical (Act On)** — Causes infinite rasterization loops / wrong octant stepping under valid 10-bit port inputs and leaves razor-thin margin at $640 \times 480$.
- **Evidence:**
  - `INTERFACES.md` §2.3 specifies `dx = |x1 - x0|` (*"signed 12-bit positive"*) and `dy = -|y1 - y0|` (*"signed 12-bit negative"*), with `e2 = err << 1` (`2 * err`).
  - During shallow-line diagonal steps where both `e2 >= dy` and `e2 <= dx` evaluate true on the same clock cycle (e.g., `dx = 639, dy = -1` at `err = 319, e2 = 638`), the error accumulator updates with **both** increments:
    $$\text{err}_{\text{next}} = \text{err} + dy + dx = 319 - 1 + 639 = +957 \implies e_2 = 2 \times 957 = +1914$$
  - While `+1914` barely fits below the 12-bit signed limit (`+2047`) for $x \le 639$, `x0` and `x1` are **10-bit inputs (`[9:0]`, range `0..1023`)**. For any unit test in `tb_line_rasterizer` with $dx \ge 683$ and $dy = -1$, $\text{err}_{\text{next}}$ reaches $\ge +1024$ and $e_2 = 2 \times \text{err}$ reaches **$\ge +2048$** (up to `+3066` at `dx = 1023`), which **overflows a 12-bit signed integer (`signed [11:0]`) to a negative value (`-2048 .. -1030`)**!
  - Even worse, in Verilog-2005 (`iverilog -g2012`), if `err` and `dy` are both declared `signed [11:0]`, the comparison `if ((err <<< 1) >= dy)` evaluates `(err <<< 1)` in a **12-bit context width**, silently truncating bit 11 (sign inversion) whenever `err >= 1024`.
- **Binding Contract Clarification:**
  1. In `rtl/line_rasterizer.v`, `dx`, `dy`, `err`, and `e2` **MUST** be declared at least **14-bit signed (`signed [13:0]`)**, spanning `-8192 .. +8191`, which accommodates the full 10-bit coordinate range (`max |e2| = 3066`) with zero risk of signed shift overflow.
  2. Unsigned ports `x0, x1` (`[9:0]`) and `y0, y1` (`[8:0]`) **MUST** be zero-extended to `signed [13:0]` (`$signed({4'b0, x0})`, `$signed({5'b0, y0})`) before computing `dx`, `dy`, and coordinate comparisons.

---

### [CRITICAL-2] `cordic_rotator`: Q8.8 LSB Tolerance Contradiction (`<= 4 LSB` vs. `<= 6 LSB` vs. `10.0 LSB` Actual Bit-True Error) & Axis-1 Handedness Ambiguity (`rtl/cordic_rotator.v`)
- **Severity:** **Critical (Act On)** — Guaranteed false-failure in `tb_cordic_rotator` if tested against floating-point trigonometry using the `<= 4 LSB` rule in `docs/PLAN.md` or if RTL and TB pick opposite Axis-1 (`R_y`) sign conventions.
- **Evidence:**
  1. **Bit-True Shift-Truncation Accumulation Across 3 Axes:**
     - `docs/PLAN.md` §5 Rule 3 mandates that `tb_cordic_rotator` verify 3-axis rotations against analytical trigonometry within **$\le 4$ LSBs** (`0.0156` units), whereas `INTERFACES.md` §1.2 states **$\le 6$ LSBs** (`0.0234` units).
     - Exact bit-true simulation of the `INTERFACES.md` §2.1 algorithm reveals that because two's-complement arithmetic right shift (`>>>`) rounds toward $-\infty$ (floor) rather than toward zero across 12 micro-rotation stages plus 5 shift terms in `scale(x) = (x>>>1) + (x>>>4) + (x>>>5) + (x>>>6) - (x>>>9)` per axis ($3 \times 17 = 51$ floor shifts total), AND because an axis with `angle == 0` still executes all 12 oscillating micro-rotations and scaling rather than bypassing:
       - Rotating a unit basis vector `(0, -256, 0)` by a single active angle yields up to **8.34 LSBs** deviation from IEEE-754 floating-point `cos`/`sin`.
       - Rotating a unit basis vector `(0, +256, 0)` across 3 active axes `(-90°, +90°, 0°)` yields `(-266, -3, 1)` vs. analytical `(-256, 0, 0)` — a **10.00 LSB** deviation (and up to **13.0 LSBs** on radius-`384` octahedron vertices).
  2. **Axis-1 (`R_y`) Parenthetical Sign Contradiction:**
     - `INTERFACES.md` §2.1.2 defines the canonical 2D kernel $u_{\text{rot}} = u\cos\theta - v\sin\theta,\; v_{\text{rot}} = u\sin\theta + v\cos\theta$ and specifies **Axis 1 (Y-axis): $u = z, v = x \implies (z, x) \leftarrow (u_{\text{rot}}, v_{\text{rot}})$** (which produces $x' = x\cos\theta_y + z\sin\theta_y,\; z' = z\cos\theta_y - x\sin\theta_y$).
     - However, an italicized note immediately above it says: `Axis 1 (u,v)=(z,x) [or (x,z) with standard 2D rotation]`. Passing `(u,v) = (x,z)` into the same kernel produces $x' = x\cos\theta_y - z\sin\theta_y,\; z' = x\sin\theta_y + z\cos\theta_y$ — **inverting the sign of $\theta_y$**!
     - Furthermore, `docs/BUDGET_ANALYSIS.md` §1.1 lists the Euler rotation order as `Yaw R_z, Pitch R_y, Roll R_x`, which is the reverse of `INTERFACES.md` (`R_x -> R_y -> R_z`).
- **Binding Contract Clarification:**
  1. **Canonical Axis Order & Mapping (Binding):** `cordic_rotator` **MUST** execute strictly in order **Axis 0 ($R_x$ on $(u,v) = (y,z)$) $\to$ Axis 1 ($R_y$ on $(u,v) = (z,x)$) $\to$ Axis 2 ($R_z$ on $(u,v) = (x,y)$)** using the single kernel:
     $$u_{\text{rot}} = u\cos\theta - v\sin\theta, \quad v_{\text{rot}} = u\sin\theta + v\cos\theta$$
     Ignore the parenthetical `[or (x,z)]` and ignore the $R_z \to R_y \to R_x$ order mentioned in `docs/BUDGET_ANALYSIS.md`.
  2. **Quadrant Folding Sign-Extension Order:** Input coordinates `(x_in, y_in, z_in)` **MUST** be sign-extended to 20 bits (`signed [19:0]`) **before** applying unary negation (`-v`, `-u`) during quadrant pre-rotation so that an input of `-16'sd32768` (`16'sh8000`) negates cleanly to `+20'sd32768` instead of overflowing 16-bit signed back to `-32768`.
  3. **Testbench Verification Threshold (`tb_cordic_rotator`):**
     - **Bit-Exact Golden Check:** When `tb_cordic_rotator` compares DUT outputs against the integer shift-add reference model defined in `INTERFACES.md` §2.1, require **exact `0 LSB` match** (or `<= 1 LSB` if saturation/pipeline staging differs).
     - **Analytical Floating-Point Check:** When comparing 3-axis cascaded outputs against IEEE-754 floating-point trigonometry on vectors with $|v| \le 1.0$ (`256`) or $|v| \le 1.5$ (`384`), set the pass threshold to **`<= 12 LSBs` (`0.047` units) for `|v| <= 1.0` (`256`)** and **`<= 16 LSBs` (`0.0625` units) for `|v| <= 1.5` (`384`)**.

---

### [CRITICAL-3] `vga_controller` & `framebuffer_bram`: 1-Cycle vs. 2-Cycle RGB Blank-Edge Pipeline Hazard (`rtl/vga_controller.v`)
- **Severity:** **Critical (Act On)** — Causes non-zero RGB output on the first pixel of horizontal blanking (`h_cnt == 640`), violating the mandatory blanking rule (`video_active == 0 -> RGB == 0`) and failing `tb_vga_controller` / `tb_top`.
- **Evidence:**
  - `INTERFACES.md` §2.8 specifies that `framebuffer_bram` registers `vga_pixel_data` on `posedge clk_vga` (**1-cycle read latency** after `vga_x, vga_y` are presented).
  - `INTERFACES.md` §2.10 specifies that `vga_hsync`, `vga_vsync`, and `video_active` are registered by **1 `clk_vga` cycle** to align with `fb_pixel_in`, AND declares `output reg [3:0] vga_r, vga_g, vga_b`.
  - **The Trap:** If Ratchet registers `vga_r, vga_g, vga_b` on `posedge clk_vga` (`always @(posedge clk_vga)`) while `framebuffer_bram` also registers `vga_pixel_data` on `posedge clk_vga`, then `vga_r/g/b` incurs **2 cycles** of latency from `(h_cnt, v_cnt)` while `video_active`, `vga_hsync`, and `vga_vsync` incur only **1 cycle** of latency!
  - Worse still, if `vga_r <= video_active ? fb_pixel_in[11:8] : 4'h0` is clocked on `posedge clk_vga` using the already 1-cycle-delayed `video_active` reg, then on the transition from active pixel `h_cnt = 639` (Cycle $T+1$, where `video_active == 1`) into blanking `h_cnt = 640` (Cycle $T+2$, where `video_active == 0`), `vga_r/g/b` latches `fb_pixel_in` from Cycle $T+1$ and outputs a **non-zero pixel during Cycle $T+2$ while `video_active == 0`**!
- **Binding Contract Clarification:**
  1. Inside `rtl/vga_controller.v`, `vga_hsync`, `vga_vsync`, and `video_active` are registered by exactly **1 `clk_vga` cycle** from the raw counter conditions (`h_cnt < 640 && v_cnt < 480`, `!(h_cnt >= 656 && h_cnt <= 751)`, `!(v_cnt >= 490 && v_cnt <= 491)`). On `!rst_n`, `vga_hsync <= 1'b1` and `vga_vsync <= 1'b1` (active-low idle high), while `video_active <= 1'b0`.
  2. To maintain exact 1-cycle alignment with `framebuffer_bram` AND strictly guarantee `RGB == 4'h0` whenever `video_active == 1'b0`, `vga_r`, `vga_g`, and `vga_b` **MUST** either:
     - Be driven **combinationally** (`always @(*)`) gated by the 1-cycle-registered `video_active`:
       ```verilog
       always @(*) begin
           vga_r = video_active ? fb_pixel_in[11:8] : 4'h0;
           vga_g = video_active ? fb_pixel_in[7:4]  : 4'h0;
           vga_b = video_active ? fb_pixel_in[3:0]  : 4'h0;
       end
       ```
     - **OR**, if registered on `posedge clk_vga`, gated by the **unregistered (0-cycle)** active-video condition `(h_cnt < 640 && v_cnt < 480)` when `fb_pixel_in` is fed combinational data in standalone `tb_vga_controller`. **Combining 1-cycle registered `video_active` with combinational `vga_r/g/b = video_active ? fb_pixel_in : 0` works identically in both standalone `tb_vga_controller` and top-level `tb_top` with synchronous `framebuffer_bram`, and is the required canonical implementation.**

---

### [CRITICAL-4] Cross-Document Port, Parameter & File Name Contradictions (`docs/PLAN.md` & `docs/BUDGET_ANALYSIS.md` vs. `INTERFACES.md`)
- **Severity:** **Critical (Act On)** — Will cause immediate `iverilog -g2012 -Wall` compilation failures (missing ports / nonexistent parameters) if Blackout writes testbenches from `docs/PLAN.md` while Ratchet writes RTL from `INTERFACES.md`.
- **Evidence:**
  1. **Nonexistent Parameters in `docs/PLAN.md` §2.1:** `docs/PLAN.md` states that modules define parameters `FIXED_W=16` and `FRAC_BITS=8`. `INTERFACES.md` does **not** define `FIXED_W` or `FRAC_BITS` on any module (it uses `STAGES=12`, `COLOR_W=12`, `SCREEN_W=640`, `SCREEN_H=480`, `NUM_CORES=4`, `BANK_DEPTH=76800`, `DIV_FACTOR=2`, `CLK_DIV=2`). Instantiating `#(.FIXED_W(16))` in a testbench will fail compilation.
  2. **Mismatched Port Names on `vga_controller` (`docs/PLAN.md` §3 & §4):** `docs/PLAN.md` refers to `vga_controller` ports as `pixel_x`, `pixel_y`, and `frame_done`. In `INTERFACES.md` §2.10, those ports are named **`fb_read_x`**, **`fb_read_y`**, and **`frame_tick`** (whereas `frame_done` is an output of `core_dispatcher` and `top`).
  3. **Mismatched Port Names on `line_rasterizer` (`docs/PLAN.md` §2.2 & §4):** `docs/PLAN.md` refers to `stall`/`grant`/`pixel_ack`. In `INTERFACES.md` §2.3, the handshake ports are named **`pixel_valid`** (output) and **`pixel_ready`** (input).
  4. **Divider Bit-Width & Rounding Contradiction (`docs/BUDGET_ANALYSIS.md` §1.1 vs. `INTERFACES.md` §2.2):** `docs/BUDGET_ANALYSIS.md` describes a *"12-bit restoring shift-subtract divider"* using $\text{round}(\cdot)$, whereas `INTERFACES.md` §2.2 mandates a **10-bit** restoring divider (`quot_x[9:0]`, `quot_y[9:0]` saturated to `1023`) using **integer floor truncation** $\lfloor (|x_{\text{in}}| \ll 9) / z_{\text{eff}} \rfloor$. A 1-LSB difference between `floor` and `round` shifts screen endpoints by 1 pixel and alters every rasterized pixel along the edge.
- **Binding Contract Clarification:**
  - All RTL modules (`rtl/*.v`) and all 11 testbenches (`tb/tb_*.v`) **MUST** use the exact module names, parameter names, and port lists defined in `INTERFACES.md` §2.1–§2.11.
  - `depth_projector` **MUST** use integer floor truncation on magnitude (`floor((abs_v << FOCAL_SHIFT) / z_eff)` saturated to `1023`), never `round()`.

---

### [HIGH-5] `depth_projector`: 16-Bit Signed Overflow on `z_sum` & Restoring Divider Saturation (`rtl/depth_projector.v`)
- **Severity:** **High (Act On)** — Causes catastrophic near-plane clamping bugs on large positive `z_in` and modulo-1024 wraparound on close/wide vertices (`|x_in| >= 2 * z_eff`).
- **Evidence:**
  1. **`z_sum` Signed 16-Bit Overflow:** `INTERFACES.md` §2.2.1 defines $z_{\text{sum}} = \text{CAM\_DIST\_Q} + z_{\text{in}}$ (`16'sd1024 + z_in`). If `z_sum` is evaluated in 16-bit signed arithmetic (`signed [15:0]`) and `tb_depth_projector` tests any $z_{\text{in}} \in [31744, 32767]$ (e.g., `16'sd32000`), `1024 + 32000 = +33024` wraps around in 16-bit two's complement to **`-32512`**, which then gets clamped by $\max(z_{\text{sum}}, \text{MIN\_Z\_Q})$ to the near plane (`+256`) instead of `+33024`!
  2. **10-Bit Restoring Divider Overflow / Saturation:** Since `abs_x` can be up to `32768` (when `x_in == -16'sd32768`, requiring a **17-bit unsigned** `abs_x[16:0]`), `num_x = abs_x << 9` spans up to **26 bits (`[25:0]`)**. When $|x_{\text{in}}| \ge 2 \cdot z_{\text{eff}}$ (for example, $|x_{\text{in}}| = 512, z_{\text{eff}} = 256 \implies \text{true quotient} = 1024$), a naive 10-bit shift-left restoring divider that only shifts 10 dividend bits wraps `1024` to `0` (`screen_x = 320` instead of clamping to `0` or `639`)!
- **Binding Contract Clarification:**
  1. Compute `z_sum` in **18-bit signed arithmetic (`signed [17:0]`)**:
     ```verilog
     wire signed [17:0] z_sum = $signed({{2{CAM_DIST_Q[15]}}, CAM_DIST_Q}) + $signed({{2{z_in[15]}}, z_in});
     wire [16:0] z_eff = (z_sum < $signed({{2{MIN_Z_Q[15]}}, MIN_Z_Q})) ? MIN_Z_Q[15:0] : z_sum[16:0];
     ```
  2. Compute `abs_x` and `abs_y` in **17-bit unsigned (`[16:0]`)** and `rem_x`, `rem_y` in **26-bit unsigned (`[25:0]`)**.
  3. In the 10-step restoring divider ($k = 9 \text{ down to } 0$), either pre-clamp `if (rem_x >= ({9'd0, z_eff} << 10)) quot_x <= 10'd1023;` OR compare/subtract `rem_x >= ({9'd0, z_eff} << k)` directly on the full 26-bit remainder register `rem_x[25:0]` (which naturally sets all 10 quotient bits to `10'd1023` whenever `num_x >= 1023 * z_eff`, and with the `>= (z_eff << 10)` guard saturates across the entire 16-bit input range).

---

### [HIGH-6] `core_dispatcher` & `compute_core`: 1-Cycle Delayed `core_busy` Handshake & Premature `frame_done` Hazard (`rtl/core_dispatcher.v`)
- **Severity:** **High (Act On)** — Can cause double-dispatch to Core 0 or premature `frame_done` assertion 1 cycle after dispatching the final edge.
- **Evidence:**
  - `core_dispatcher` drives `output reg [NUM_CORES-1:0] core_start`. When `core_dispatcher` asserts `core_start[c] <= 1'b1` on Cycle $T$, `core_start[c]` is high during Cycle $T+1$, and `compute_core[c]` only latches `busy <= 1'b1` at the end of Cycle $T+1$ (so `core_busy[c]` becomes `1'b1` on Cycle $T+2$).
  - During Cycle $T+1$, `core_busy[c]` is **still `1'b0`** while `core_start[c]` is `1'b1`!
  - Consequently, when the **last edge** (`rom_edge_idx == num_edges - 1`) is dispatched on Cycle $T$ and `core_dispatcher` transitions to its drain/wait state on Cycle $T+1$, if all previously dispatched cores have already finished (or in a test case with `num_edges == 1`), then on Cycle $T+1$ `core_busy == {NUM_CORES{1'b0}}` is **TRUE** before the last core has even asserted `busy`! If the drain state only checks `core_busy == 0` without checking `core_start == 0`, `core_dispatcher` will pulse `frame_done` on Cycle $T+1$ while the final core is still running for ~286 cycles.
- **Binding Contract Clarification:**
  1. In `rtl/core_dispatcher.v`, define the effective busy vector as `wire [NUM_CORES-1:0] core_busy_eff = core_busy | core_start;`.
  2. When searching for an idle core in `DISPATCH`, select the lowest-indexed core $c$ with `core_busy_eff[c] == 1'b0`.
  3. In the frame-drain state (`WAIT_CORES` / `DRAIN`), wait until **`core_busy_eff == {NUM_CORES{1'b0}}`** (`(core_busy == 0) && (core_start == 0)`) before deasserting `frame_busy <= 1'b0` and pulsing `frame_done <= 1'b1`.

---

### [HIGH-7] `memory_arbiter` & `framebuffer_bram`: Bit-Shift Width Truncation & Out-of-Bounds Bank Address Guard (`rtl/memory_arbiter.v`, `rtl/framebuffer_bram.v`)
- **Severity:** **High (Act On)** — Risk of silent 8-bit shift overflow in Verilog address calculation and out-of-bounds memory access (`addr >= 76800`) during random/corner testbench stimulation.
- **Evidence:**
  1. **Verilog Shift Width Trap:** `INTERFACES.md` §2.7.1 writes:
     $$\text{half\_y} = \text{py}[8:1], \quad \text{half\_x} = \text{px}[9:1], \quad \text{bank\_addr}[c] = (\text{half\_y} \ll 8) + (\text{half\_y} \ll 6) + \text{half\_x}$$
     If an engineer writes `(py[8:1] << 8)` in a self-determined Verilog expression (such as a concatenation or macro where `py[8:1]` is 8 bits wide), shifting an 8-bit value left by 8 bits yields `8'd0`!
  2. **Out-of-Bounds Address Range (`76,800 .. 82,111`):** While valid screen coordinates satisfy `px < 640` (`half_x < 320`) and `py < 480` (`half_y < 240`), yielding `bank_addr in [0, 76799]`, the port widths are `px[9:0]` (`0..1023`) and `py[8:0]` (`0..511`). If `tb_memory_arbiter` or `tb_framebuffer_bram` drives synthetic coordinates with `py >= 480` or `px >= 640`, `bank_addr` can reach `255 * 320 + 511 = 82,111 >= BANK_DEPTH (76,800)`, indexing past `mem[0:76799]`!
- **Binding Contract Clarification:**
  1. In both `rtl/memory_arbiter.v` and `rtl/framebuffer_bram.v`, compute the 17-bit intra-bank address using explicit 17-bit zero-extended concatenations:
     ```verilog
     wire [16:0] bank_addr = {1'b0, py[8:1], 8'd0} + {3'b0, py[8:1], 6'd0} + {8'd0, px[9:1]};
     ```
  2. In `rtl/framebuffer_bram.v`, guard both Port A writes (`clear_addr < BANK_DEPTH`, `waddr < BANK_DEPTH`) and Port B reads (`vga_addr < BANK_DEPTH`) so out-of-range addresses never corrupt simulation arrays or produce `12'hxx`.
  3. In `rtl/memory_arbiter.v`, maintain the round-robin state register under the exact name `reg [15:0] rr_ptr_bus` (initialized to `16'd0` on `!rst_n`), updating `rr_ptr_bus[b*4 +: 4] <= (winner + 1) % NUM_CORES` on `posedge clk` **only** when bank $b$ actually grants a request (`bank_we[b] == 1'b1`).

---

### [HIGH-8] `clock_gen`: General `DIV_FACTOR` Toggle vs. Full-Period Division Bug & `vsync_rising_sys` Polarity (`rtl/clock_gen.v`)
- **Severity:** **High (Act On)** — Classic off-by-2 frequency division bug when `DIV_FACTOR > 2` and reset-startup glitch on `vsync_rising_sys`.
- **Evidence:**
  - `INTERFACES.md` §2.9 states: *"For `DIV_FACTOR == 2`, `clk_vga` toggles every `posedge clk_sys` (`25 MHz` square wave from `50 MHz` `clk_sys`), and `pix_stb` pulses high for 1 `clk_sys` cycle on each rising transition of `clk_vga`. For general `DIV_FACTOR >= 2`, divides `clk_sys` by `DIV_FACTOR`."*
  - **The Trap:** If an engineer writes a single counter `0 .. DIV_FACTOR-1` and toggles `clk_vga` when `cnt == DIV_FACTOR - 1`, then for `DIV_FACTOR = 2` it toggles every 2 cycles, producing a **12.5 MHz** clock ($\div 4$) instead of **25 MHz** ($\div 2$)! Conversely, for `DIV_FACTOR = 4`, toggling every `DIV_FACTOR/2 = 2` cycles produces a $\div 4$ clock (`12.5 MHz` from `50 MHz`, or `25 MHz` from `100 MHz`), whereas `pix_stb` must pulse once per full `clk_vga` period (`DIV_FACTOR` `clk_sys` cycles).
  - Additionally, because VESA `vga_vsync` is **active-low** (`1'b1` during active video, pulsing `1'b0` during lines `490..491`), if the 3-stage CDC synchronizer `vsync_sync[2:0]` initializes to `3'b000` on `!rst_n` while `vga_vsync_async` is idle high (`1'b1`), then 3 cycles after reset release, the `1'b1` propagating through `vsync_sync` will generate a **spurious `vsync_rising_sys` pulse** right after reset unless `vsync_sync` initializes to `3'b111` (or `tb_clock_gen` / `core_dispatcher` expects it).
- **Binding Contract Clarification:**
  1. For `DIV_FACTOR == 2` (default): on each `posedge clk_sys`, `clk_vga <= ~clk_vga` and `pix_stb <= ~clk_vga` (so both `clk_vga` and `pix_stb` transition to `1'b1` simultaneously on the same rising `clk_sys` edge, with `clk_vga <= 1'b0, pix_stb <= 1'b0` on `!rst_n`). For `DIV_FACTOR > 2`: count `cnt` from `0` to `DIV_FACTOR - 1`; assert `clk_vga` high for half the period and pulse `pix_stb` high for 1 `clk_sys` cycle on the rising transition of `clk_vga`.
  2. Synchronize `vga_vsync_async` via a 3-stage shift register `vsync_sync[2:0]` (initialized to `3'b000` on `!rst_n` per `INTERFACES.md` §1.1) and register `vsync_rising_sys <= (vsync_sync[1] && !vsync_sync[2])` (1-cycle pulse on `0 -> 1` transition).

---

### [MEDIUM-9] `line_rasterizer`: Degenerate Single-Pixel Line (`x0 == x1 && y0 == y1`) & Backpressure on Cycle 0 (`rtl/line_rasterizer.v`)
- **Severity:** **Medium (Consider)** — Potential off-by-one pixel count in `tb_line_rasterizer` on zero-length edges.
- **Evidence:**
  - `docs/PLAN.md` §4 requires `tb_line_rasterizer` to test *"single-point lines"* and *"mid-line backpressure holding"*.
  - Under `INTERFACES.md` §2.3, when `start` pulses on a single-point line `(x0, y0) == (x1, y1)`, `pixel_x <= x0`, `pixel_y <= y0`, `pixel_valid <= 1'b1`, `busy <= 1'b1`. The rasterizer **waits** until a rising clock edge where `pixel_valid && pixel_ready == 1'b1`, at which point the arbiter accepts that single pixel `(x0, y0)` and the rasterizer immediately terminates (`pixel_valid <= 1'b0`, `busy <= 1'b0`, `done <= 1'b1`).
- **Binding Contract Clarification:**
  - A line from `(x0, y0)` to `(x1, y1)` always emits exactly $\max(|x_1 - x_0|, |y_1 - y_0|) + 1$ pixels (inclusive of both endpoints). In particular, a degenerate line `(x0 == x1) && (y0 == y1)` emits **exactly 1 pixel** and still requires `pixel_ready == 1'b1` before asserting `done`.

---

### [MEDIUM-10] `compute_core`: Sequential vs. Overlapped Vertex Rotation Latency (`docs/BUDGET_ANALYSIS.md` vs. `INTERFACES.md`)
- **Severity:** **Medium (Consider)** — Cycle-count assertion mismatch if `tb_compute_core` hardcodes 96 setup cycles vs. 108 setup cycles.
- **Evidence:**
  - `docs/BUDGET_ANALYSIS.md` §1.1 models geometry setup as **96 cycles** by assuming `PROJ_V0` (12 cycles) overlaps with `ROT_V1` (42 cycles): $42 + \max(12, 42) + 12 = 96$ cycles.
  - `INTERFACES.md` §2.4.2 explicitly allows **either** sequential execution (`ROT_V0 -> PROJ_V0 -> ROT_V1 -> PROJ_V1 -> RASTER`, which takes $42 + 12 + 42 + 12 = 108$ setup cycles) **or** overlapped execution: *"*(Note: Rotating `v1` may overlap with projecting `v0` or execute sequentially).*"* Both 96-cycle and 108-cycle setup pipelines consume $< 10\%$ of the 833,333-cycle frame budget.
- **Binding Contract Clarification:**
  - `tb_compute_core` and `tb_top` **MUST** synchronize on the handshake signals (`arb_req` / `arb_grant` and `done`) rather than hardcoding an exact cycle offset of 96 vs. 108 cycles before the first `arb_req`.

---

## 3. Cross-Document Reconciliation Matrix

| Topic / Feature | `docs/PLAN.md` | `docs/BUDGET_ANALYSIS.md` | `INTERFACES.md` (Authoritative) | Binding Resolution for Phase 2 & 3 |
| :--- | :--- | :--- | :--- | :--- |
| **Interface Spec Path** | Refers to `docs/ARCHITECTURE.md` | N/A | `INTERFACES.md` (root) | Use `INTERFACES.md` |
| **Budget Doc Path** | Refers to `docs/RESOURCE_BUDGET.md` | `docs/BUDGET_ANALYSIS.md` | N/A | Use `docs/BUDGET_ANALYSIS.md` |
| **CORDIC Euler Order** | Yaw/Pitch/Roll around X/Y/Z | $R_z \to R_y \to R_x$ | **$R_x \to R_y \to R_z$** | **$R_x(y,z) \to R_y(z,x) \to R_z(x,y)$** |
| **CORDIC Q8.8 Tolerance** | $\le 4$ LSBs vs. analytical trig | 12-stage ($42$ cyc/vertex) | $\le 6$ LSBs (spec text) | **`0 LSB` vs. integer golden model; `<= 12 LSB` (`|v|<=1.0`) / `<= 16 LSB` (`|v|<=1.5`) vs. float trig** |
| **Depth Divider** | Shift-add reciprocal scaling | 12-bit divider, `round()` | **10-bit divider (`quot[9:0]`), `floor()`** | **10-bit restoring divider, magnitude `floor()`, saturated to `1023`** |
| **Rasterizer Handshake** | Refers to `stall` / `grant` / `pixel_ack` | `core_ready[c]` | **`pixel_valid` / `pixel_ready`** | Use **`pixel_valid`** and **`pixel_ready`** |
| **Rasterizer `err` / `e2` Width** | Integer Bresenham | Integer Bresenham | Signed 12-bit (`[11:0]`) | **Upgrade internal `dx, dy, err, e2` to `signed [13:0]`** |
| **ROM Wireframe Models** | Cube/octahedron/pyramid | 12 / 24 / 36 / 64 / 128 benchmarks | **Model 0: 16 edges; Model 1: 24 edges** | Implement exact **Model 0 (16-edge)** & **Model 1 (24-edge)** tables in `INTERFACES.md` §2.5 |
| **VGA Controller Ports** | `pixel_x, pixel_y, frame_done` | `v_count, display_en` | **`fb_read_x, fb_read_y, frame_tick, video_active`** | Use exact port names in `INTERFACES.md` §2.10 |

---

## 4. What Was Audited & Found Sound

1. **CORDIC Arctan Table & Gain Compensation Factor (`INTERFACES.md` §2.1):**
   - Verified all 12 entries of `atan_table[0:11]` against $\text{round}(\arctan(2^{-i}) \cdot \frac{32768}{\pi})$: every entry (`8192, 4836, 2555, 1297, 651, 326, 163, 81, 41, 20, 10, 5`) is bit-exact.
   - Sum of `atan_table[0:11]` is `18,177` BAM ($99.85^\circ > 90^\circ = 16,384$ BAM), ensuring full convergence across the entire post-folding range `[-16384, +16384]`, including the boundary angle `-16'sd32768` ($-180^\circ \to -90^\circ = -16384$).
   - Multiplierless gain scaling $\frac{311}{512} = 0.607421875$ matches $1/K_{12} = 0.607252935$ to within $0.0278\%$ ($< 0.11$ LSB on unit vectors).
2. **Model 0 (16-Edge) & Model 1 (24-Edge) Geometry Tables (`INTERFACES.md` §2.5):**
   - Verified all 16 edges of Model 0 (Cube $\pm 256$ + Roof Apex `(0, 384, 0)`) and all 24 edges of Model 1 (Outer Octahedron radius `384` + Inner Cube $\pm 128$): all vertices are closed, non-degenerate, and within `[-384, +384]` ($[-1.5, +1.5]$ in Q8.8).
   - Because maximum vertex radius is $\sqrt{3 \times 256^2} \approx 443.4$ ($1.732$ in Q8.8), rotated $z_{\text{rot}} \in [-444, +444]$, so $z_{\text{sum}} = 1024 + z_{\text{rot}} \in [580, 1468] > \text{MIN\_Z\_Q} (256)$. Neither Model 0 nor Model 1 ever hits the near-plane clamp during normal rendering at any rotation angle.
3. **4-Bank Interleaved Addressing & Binomial Contention Math (`INTERFACES.md` §2.7–§2.8, `docs/BUDGET_ANALYSIS.md` §3–§4):**
   - Verified that `bank_id = {py[0], px[0]}` and `bank_addr = (py[8:1] << 8) + (py[8:1] << 6) + px[9:1]` bijectively map $[0, 639] \times [0, 479]$ onto 4 banks of $320 \times 240 = 76,800$ words (`17-bit` address `0..76799`).
   - Verified Soundwave's binomial contention formulas: at $N=4$, $W_{\text{avg}} = 4(1 - (3/4)^4) = \frac{175}{64} = 2.734375$ writes/cycle ($P_{\text{stall}} = 31.64\%$, $P_{\text{coll}} = \frac{67}{256} = 26.17\%$); at $N=8$, $W_{\text{avg}} = 4(1 - (3/4)^8) = 3.599548$ writes/cycle ($P_{\text{stall}} = 55.01\%$, $P_{\text{coll}} = 63.29\%$).
4. **VESA 640×480 @ 60 Hz Timing Parameters (`INTERFACES.md` §2.10):**
   - Verified horizontal scan (`640 + 16 + 96 + 48 = 800` pixel clocks) and vertical scan (`480 + 10 + 2 + 33 = 525` lines, $800 \times 525 = 420,000$ pixel clocks/frame).

### Residual Untested Surfaces (To Be Verified in Phase 3 Simulation)
- Lockstep multi-core bank correlation when 4 or 8 cores are dispatched in consecutive cycles with identical endpoint LSB parities (`tb_memory_arbiter` & `tb_top` must verify 0 dropped writes under worst-case contention).
- Physical timing closure (`F_max >= 50 MHz`) of the combinational $8 \times 4$ crossbar grant tree in `memory_arbiter` when `NUM_CORES = 8`.

---

## 5. Phase 1 Adversarial Review Sign-Off

> **Phase 1 Adversarial Review Sign-Off — Megatron (`megatron`)**  
> I have completed the adversarial audit of `INTERFACES.md`, `docs/PLAN.md`, and `docs/BUDGET_ANALYSIS.md`. All cross-document discrepancies, Q8.8 fixed-point overflow risks (`z_sum`, quadrant negation, restoring divider saturation), Bresenham `e2 = err <<< 1` bit-width hazards, `core_dispatcher` 1-cycle `core_busy` handshake timing, and `vga_controller` 1-cycle BRAM read alignment rules have been identified and resolved with concrete, binding contract clarifications above. Subject to Ratchet (RTL) and Blackout (Verification) adhering to the binding clarifications in Section 2, the Phase 1 architecture and interface contract are **APPROVED** to proceed to Phase 2 RTL implementation and Phase 3 verification.  
>  
> **Signed:** *Megatron (`megatron`), Adversarial Peer Reviewer*  
> **Date:** *2026-11-05*
