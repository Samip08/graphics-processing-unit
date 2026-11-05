# Hardware Architecture & RTL Interface Contract (`INTERFACES.md`)

**Project:** Multi-Core FPGA 3D Wireframe Graphics Accelerator  
**Target Standard:** IEEE 1364-2005 / IEEE 1800-2012 (`iverilog -g2012 -Wall`, FPGA-synthesizable RTL)  
**Author:** Onyx (Domain & Hardware Architecture Specialist)  
**Audience:** Ratchet (RTL Implementation) & Blackout (Independent Verification & Self-Checking Testbenches)

---

## 1. Global Conventions & Numerical Standards

All RTL modules (`rtl/*.v`) and verification testbenches (`tb/*.v`) **MUST** adhere strictly to the following architectural rules without exception:

### 1.1 Reset & Clocking Discipline
- **Reset Polarity:** Active-low asynchronous reset `rst_n` across all sequential modules (`always @(posedge clk or negedge rst_n)`), except pure Dual-Port Block RAM data arrays (`framebuffer_bram`) which use synchronous port logic to guarantee FPGA BRAM macro inference.
- **Reset State:** When `!rst_n`, all state machines return to `IDLE` (`0`), all handshakes (`busy`, `done`, `pixel_valid`, `arb_req`, `core_start`, `fb_clear_we`, `frame_busy`, `frame_done`) deassert to `0`, and all counters/accumulators reset to `0` (or their parameterized initial values where explicitly specified).
- **Zero Multiplier / Divider Rule:** The 3D geometry and rasterization datapath (`cordic_rotator`, `depth_projector`, `line_rasterizer`, `compute_core`) **MUST NOT** contain any `*`, `/`, or `%` operators in synthesizable logic. All rotations, gain compensations, perspective divisions, and address calculations must be implemented strictly with bit-shifts, additions, and subtractions.

### 1.2 Fixed-Point Coordinate Format (Signed Q8.8)
- **Type:** 16-bit two's complement signed integer (`signed [15:0]`).
- **Layout:** 1 sign bit (`[15]`), 7 integer magnitude bits (`[14:8]`), 8 fractional bits (`[7:0]`).
- **Scale Factor:** `256` (`1 << 8`). Real value $V_{\text{real}} = \frac{\text{int16\_val}}{256.0}$.
- **Range & Resolution:** $[-128.0, +127.99609375]$ with resolution $2^{-8} = 0.00390625$.
- **Reference Constants:**
  - `+1.0` = `16'sd256` (`16'h0100`)
  - `-1.0` = `-16'sd256` (`16'hFF00`)
  - `+0.5` = `16'sd128` (`16'h0080`)
  - `-0.5` = `-16'sd128` (`16'hFF80`)
  - `+1.5` = `16'sd384` (`16'h0180`)
  - `-1.5` = `-16'sd384` (`16'hFE80`)
  - `+4.0` (`CAM_DIST_Q`) = `16'sd1024` (`16'h0400`)

### 1.3 Binary Angular Measurement (Signed 16-bit BAM)
- **Type:** 16-bit two's complement signed integer (`signed [15:0]`).
- **Mapping:** Full circle $360^\circ = 65536$ counts; $\theta_{\text{deg}} = \frac{\text{bam\_val} \times 180.0}{32768.0}$.
- **Reference Angles:**
  - `0 deg` = `16'sd0` (`16'h0000`)
  - `+45 deg` = `16'sd8192` (`16'h2000`)
  - `+90 deg` = `16'sd16384` (`16'h4000`)
  - `-90 deg` = `-16'sd16384` (`16'hC000`)
  - `+180 deg / -180 deg` = `-16'sd32768` (`16'h8000`)
- **Wraparound:** Standard 16-bit modular addition/subtraction naturally wraps across the $\pm 180^\circ$ boundary without special overflow logic.

### 1.4 Color Format (12-bit RGB444)
- **Width:** `COLOR_W = 12` (`[11:0]`).
- **Bit Assignment:** `color[11:8]` = Red (`4'h0`–`4'hF`), `color[7:4]` = Green (`4'h0`–`4'hF`), `color[3:0]` = Blue (`4'h0`–`4'hF`).

---

## 2. Module-by-Module Hardware Specifications

### 2.1 `cordic_rotator` (`rtl/cordic_rotator.v`)
Iterative multiplierless 3D Euler rotation engine executing sequential 2D CORDIC rotations: first around the **X-axis** ($R_x(\text{angle\_x})$ on $(y, z)$), then around the **Y-axis** ($R_y(\text{angle\_y})$ on $(x, z)$), then around the **Z-axis** ($R_z(\text{angle\_z})$ on $(x, y)$).

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `STAGES` | `12` | Number of micro-rotation iterations per axis |

#### Port Interface
```verilog
module cordic_rotator #(
    parameter STAGES = 12
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire signed [15:0] x_in,
    input  wire signed [15:0] y_in,
    input  wire signed [15:0] z_in,
    input  wire signed [15:0] angle_x,
    input  wire signed [15:0] angle_y,
    input  wire signed [15:0] angle_z,
    output reg  signed [15:0] x_out,
    output reg  signed [15:0] y_out,
    output reg  signed [15:0] z_out,
    output reg                busy,
    output reg                done
);
```

#### Functional & Algorithmic Contract
1. **Internal Datapath Width:** Use 20-bit signed internal coordinates (`signed [19:0]`) during iteration and pre-rotation (`{{4{coord[15]}}, coord}`) to prevent intermediate overflow when vector magnitude grows by $K \approx 1.64676$.
2. **Euler Axis Order & Plane Conventions:**
   - **Axis 0 ($R_x$ by `angle_x`):** Rotates $(u, v) = (y, z)$:
     $$y' = y \cos\theta_x - z \sin\theta_x, \quad z' = y \sin\theta_x + z \cos\theta_x$$
   - **Axis 1 ($R_y$ by `angle_y`):** Rotates $(u, v) = (x, z)$:
     $$x' = x \cos\theta_y + z \sin\theta_y, \quad z' = -x \sin\theta_y + z \cos\theta_y$$
     *(Implemented with the unified CORDIC kernel by passing $(u, v) = (z, x)$ or negating the effective angle so that $x' = x\cos\theta_y + z\sin\theta_y$ and $z' = z\cos\theta_y - x\sin\theta_y$, or rotating $(u, v) = (x, z)$ with standard counter-clockwise convention $u' = u\cos\theta - v\sin\theta, v' = u\sin\theta + v\cos\theta$ — both RTL and testbench must use the standard counter-clockwise 2D plane rotation on $(u, v)$: Axis 0 $(u,v)=(y,z)$, Axis 1 $(u,v)=(z,x)$ [or $(x,z)$ with standard 2D rotation], Axis 2 $(u,v)=(x,y)$).*  
     **Exact Canonical 2D Rotation Kernel $(u, v, \theta) \to (u_{\text{rot}}, v_{\text{rot}})$:**
     $$u_{\text{rot}} = u \cos\theta - v \sin\theta, \quad v_{\text{rot}} = u \sin\theta + v \cos\theta$$
     Applied across the 3 axes as:
     - **Axis 0 (X-axis, $\theta = \text{angle\_x}$):** $u = y, \; v = z \implies (y, z) \leftarrow (u_{\text{rot}}, v_{\text{rot}})$
     - **Axis 1 (Y-axis, $\theta = \text{angle\_y}$):** $u = z, \; v = x \implies (z, x) \leftarrow (u_{\text{rot}}, v_{\text{rot}})$
     - **Axis 2 (Z-axis, $\theta = \text{angle\_z}$):** $u = x, \; v = y \implies (x, y) \leftarrow (u_{\text{rot}}, v_{\text{rot}})$
3. **Quadrant Pre-Rotation (`[-32768, +32767]` into `[-16384, +16384]`):**
    CORDIC micro-rotations converge within $|\theta| \le 90^\circ$ (`16384` BAM). Before iterating on each axis:
   - If $\theta > 16'sd16384$ ($+90^\circ$):
     $$u_0 = -v, \quad v_0 = +u, \quad z_{\text{ang}} = \theta - 16'sd16384$$
   - Else if $\theta < -16'sd16384$ ($-90^\circ$):
     $$u_0 = +v, \quad v_0 = -u, \quad z_{\text{ang}} = \theta + 16'sd16384$$
   - Else:
     $$u_0 = u, \quad v_0 = v, \quad z_{\text{ang}} = \theta$$
4. **Elementary Arctan Lookup Table (`atan_table[0:11]` in 16-bit BAM):**
   - `atan_table[0]  = 16'sd8192` ($45.000^\circ$)
   - `atan_table[1]  = 16'sd4836` ($26.565^\circ$)
   - `atan_table[2]  = 16'sd2555` ($14.036^\circ$)
   - `atan_table[3]  = 16'sd1297` ($7.125^\circ$)
   - `atan_table[4]  = 16'sd651`  ($3.576^\circ$)
   - `atan_table[5]  = 16'sd326`  ($1.790^\circ$)
   - `atan_table[6]  = 16'sd163`  ($0.895^\circ$)
   - `atan_table[7]  = 16'sd81`   ($0.448^\circ$)
   - `atan_table[8]  = 16'sd41`   ($0.224^\circ$)
   - `atan_table[9]  = 16'sd20`   ($0.112^\circ$)
   - `atan_table[10] = 16'sd10`   ($0.056^\circ$)
   - `atan_table[11] = 16'sd5`    ($0.028^\circ$)
5. **Micro-Rotation Step ($i = 0 \dots \text{STAGES}-1$):**
   - If $z_{\text{ang}} \ge 0$:
     $$u_{i+1} = u_i - (v_i \ggg i), \quad v_{i+1} = v_i + (u_i \ggg i), \quad z_{\text{ang}, i+1} = z_{\text{ang}, i} - \text{atan\_table}[i]$$
   - Else ($z_{\text{ang}} < 0$):
     $$u_{i+1} = u_i + (v_i \ggg i), \quad v_{i+1} = v_i - (u_i \ggg i), \quad z_{\text{ang}, i+1} = z_{\text{ang}, i} + \text{atan\_table}[i]$$
6. **Multiplierless Gain Compensation ($1/K \approx 0.607421875$):**
   After `STAGES` iterations on an axis, compensate the CORDIC gain $K \approx 1.646760$ using the exact shift-add identity:
   $$\text{scale}(x) = (x \ggg 1) + (x \ggg 4) + (x \ggg 5) + (x \ggg 6) - (x \ggg 9)$$
   *(Note: $2^{-1} + 2^{-4} + 2^{-5} + 2^{-6} - 2^{-9} = \frac{256 + 32 + 16 + 8 - 1}{512} = \frac{311}{512} = 0.607421875$, matching $1/K_{12} = 0.607253$ to within $0.028\%$ with zero DSP multipliers).*
7. **Handshake Timing:**
   - When `start` is pulsed high while `!busy`, `busy` asserts on the next rising clock edge.
   - Upon completion of all 3 axes (~$3 \times (\text{STAGES} + 2)$ cycles), `x_out`, `y_out`, `z_out` are latched (clamped/truncated to `signed [15:0]`), `busy` deasserts (`0`), and `done` pulses high (`1`) for exactly 1 clock cycle.

---

### 2.2 `depth_projector` (`rtl/depth_projector.v`)
Perspective depth projector mapping 3D rotated Q8.8 coordinates `(x_in, y_in, z_in)` to 2D VGA pixel coordinates `(screen_x, screen_y)` using a 10-bit sequential restoring shift-subtract divider.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `SCREEN_W` | `640` | Horizontal resolution in pixels |
| `SCREEN_H` | `480` | Vertical resolution in pixels |
| `CENTER_X` | `320` | Screen X origin (`SCREEN_W / 2`) |
| `CENTER_Y` | `240` | Screen Y origin (`SCREEN_H / 2`) |
| `CAM_DIST_Q` | `16'sd1024` | Camera Z offset (`+4.0` in Q8.8) |
| `MIN_Z_Q` | `16'sd256` | Near-plane clamp (`+1.0` in Q8.8) |
| `FOCAL_SHIFT` | `9` | Focal length $f = 2^9 = 512$ pixels |

#### Port Interface
```verilog
module depth_projector #(
    parameter SCREEN_W    = 640,
    parameter SCREEN_H    = 480,
    parameter CENTER_X    = 320,
    parameter CENTER_Y    = 240,
    parameter signed [15:0] CAM_DIST_Q = 16'sd1024,
    parameter signed [15:0] MIN_Z_Q    = 16'sd256,
    parameter FOCAL_SHIFT = 9
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire signed [15:0] x_in,
    input  wire signed [15:0] y_in,
    input  wire signed [15:0] z_in,
    output reg  [9:0]         screen_x,
    output reg  [8:0]         screen_y,
    output reg                busy,
    output reg                done
);
```

#### Functional & Algorithmic Contract
1. **Effective Depth (`z_eff`):**
   $$z_{\text{sum}} = \text{CAM\_DIST\_Q} + z_{\text{in}}$$
   $$z_{\text{eff}} = \max(z_{\text{sum}}, \text{MIN\_Z\_Q}) \quad (\text{unsigned 16-bit positive integer } \ge 256)$$
2. **Numerator Scaling:**
   - Record signs: `sign_x = (x_in < 0)`, `sign_y = (y_in < 0)`.
   - Compute magnitudes: `abs_x = sign_x ? -x_in : x_in`, `abs_y = sign_y ? -y_in : y_in`.
   - Numerators: `num_x = abs_x << FOCAL_SHIFT` (`abs_x << 9`), `num_y = abs_y << FOCAL_SHIFT` (`abs_y << 9`).
3. **10-bit Sequential Restoring Shift-Subtract Divider:**
   - Computes 10-bit unsigned quotients `quot_x[9:0]` and `quot_y[9:0]` over 10 clock cycles ($k = 9 \text{ down to } 0$), either in parallel (dual restoring units for X and Y simultaneously in 10 cycles) or sequentially, such that:
     $$\text{quot\_x} = \min\left(\left\lfloor \frac{|x_{\text{in}}| \ll 9}{z_{\text{eff}}} \right\rfloor, 1023\right), \quad \text{quot\_y} = \min\left(\left\lfloor \frac{|y_{\text{in}}| \ll 9}{z_{\text{eff}}} \right\rfloor, 1023\right)$$
   - No `/` or `*` operators are used.
4. **Screen Coordinate Mapping & Clamping:**
   - Signed intermediate screen coordinates:
     $$sx = \text{sign\_x} \; ? \; (\text{CENTER\_X} - \text{quot\_x}) : (\text{CENTER\_X} + \text{quot\_x})$$
     $$sy = \text{sign\_y} \; ? \; (\text{CENTER\_Y} + \text{quot\_y}) : (\text{CENTER\_Y} - \text{quot\_y})$$
     *(Note: Positive 3D Y points **upward**, which maps to **smaller** `screen_y` rows on VGA).*
   - Clamping to valid viewport:
     $$\text{screen\_x} = \text{clamp}(sx, 0, \text{SCREEN\_W}-1) \in [0, 639]$$
     $$\text{screen\_y} = \text{clamp}(sy, 0, \text{SCREEN\_H}-1) \in [0, 479]$$
5. **Handshake Timing:**
   - Pulsing `start` asserts `busy`. When division and clamping finish, `screen_x` and `screen_y` update, `busy` deasserts, and `done` pulses high for 1 clock cycle.

---

### 2.3 `line_rasterizer` (`rtl/line_rasterizer.v`)
All-integer Bresenham line rasterizer supporting all 8 octants with backpressure handshake (`pixel_valid` / `pixel_ready`).

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `COLOR_W` | `12` | Pixel color bit-width |

#### Port Interface
```verilog
module line_rasterizer #(
    parameter COLOR_W = 12
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire [9:0]         x0,
    input  wire [8:0]         y0,
    input  wire [9:0]         x1,
    input  wire [8:0]         y1,
    input  wire [COLOR_W-1:0] color_in,
    input  wire               pixel_ready,
    output reg  [9:0]         pixel_x,
    output reg  [8:0]         pixel_y,
    output reg  [COLOR_W-1:0] pixel_color,
    output reg                pixel_valid,
    output reg                busy,
    output reg                done
);
```

#### Functional & Algorithmic Contract
1. **Initialization on `start` (when `!busy`):**
   - $dx = |x_1 - x_0|$ (signed 12-bit positive), $dy = -|y_1 - y_0|$ (signed 12-bit negative).
   - $sx = (x_0 < x_1) \; ? \; +1 : -1$, $sy = (y_0 < y_1) \; ? \; +1 : -1$.
   - $err = dx + dy$.
   - `pixel_x <= x0`, `pixel_y <= y0`, `pixel_color <= color_in`.
   - `pixel_valid <= 1'b1`, `busy <= 1'b1`, `done <= 1'b0`.
2. **Streaming & Stall Protocol (`pixel_valid && pixel_ready`):**
   - While `busy && pixel_valid`, the rasterizer holds `pixel_x`, `pixel_y`, `pixel_color`, and `pixel_valid` stable until `pixel_ready == 1'b1`.
   - On a rising clock edge where `pixel_valid && pixel_ready`:
     - If `(pixel_x == x1) && (pixel_y == y1)` (final endpoint reached):
       - `pixel_valid <= 1'b0`, `busy <= 1'b0`, `done <= 1'b1` (1-cycle pulse).
     - Else (advance to next pixel along the line):
       - Compute $e_2 = err \ll 1$ (`2 * err`).
       - Receive new error and step coordinates:
         - If $e_2 \ge dy$: $err_{\text{next}}$ adds $dy$, and `pixel_x` steps by $sx$.
         - If $e_2 \le dx$: $err_{\text{next}}$ adds $dx$, and `pixel_y` steps by $sy$.
       - `pixel_valid` remains `1'b1`.

---

### 2.4 `compute_core` (`rtl/compute_core.v`)
Self-contained 3D edge processing pipeline integrating one `cordic_rotator`, one `depth_projector`, and one `line_rasterizer`. Transforms a 3D edge `(v0 -> v1)` into a stream of 2D pixels arbitrated into the framebuffer.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `COLOR_W` | `12` | RGB444 color width |
| `CORDIC_STAGES` | `12` | Stages passed to `cordic_rotator` |
| `SCREEN_W` | `640` | Viewport width passed to `depth_projector` |
| `SCREEN_H` | `480` | Viewport height passed to `depth_projector` |

#### Port Interface
```verilog
module compute_core #(
    parameter COLOR_W       = 12,
    parameter CORDIC_STAGES = 12,
    parameter SCREEN_W      = 640,
    parameter SCREEN_H      = 480
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire signed [15:0] v0_x,
    input  wire signed [15:0] v0_y,
    input  wire signed [15:0] v0_z,
    input  wire signed [15:0] v1_x,
    input  wire signed [15:0] v1_y,
    input  wire signed [15:0] v1_z,
    input  wire [COLOR_W-1:0] edge_color,
    input  wire signed [15:0] angle_x,
    input  wire signed [15:0] angle_y,
    input  wire signed [15:0] angle_z,
    input  wire               arb_grant,
    output wire               arb_req,
    output wire [9:0]         pixel_x,
    output wire [8:0]         pixel_y,
    output wire [COLOR_W-1:0] pixel_color,
    output reg                busy,
    output reg                done
);
```

#### Functional & FSM Contract
1. **Input Latching:** On `start && !busy`, latches `v0_x/y/z`, `v1_x/y/z`, `edge_color`, and `angle_x/y/z`, sets `busy <= 1'b1`, `done <= 1'b0`.
2. **Sequential Pipeline Stages:**
   - **Stage 1 (`ROT_V0`):** Rotate `(v0_x, v0_y, v0_z)` by `(angle_x, angle_y, angle_z)` via `cordic_rotator`.
   - **Stage 2 (`PROJ_V0`):** Project rotated `v0` via `depth_projector` to obtain `(x0_scr, y0_scr)`. *(Note: Rotating `v1` may overlap with projecting `v0` or execute sequentially).*
   - **Stage 3 (`ROT_V1`):** Rotate `(v1_x, v1_y, v1_z)` by `(angle_x, angle_y, angle_z)` via `cordic_rotator`.
   - **Stage 4 (`PROJ_V1`):** Project rotated `v1` via `depth_projector` to obtain `(x1_scr, y1_scr)`.
   - **Stage 5 (`RASTER`):** Trigger `line_rasterizer` from `(x0_scr, y0_scr)` to `(x1_scr, y1_scr)` with `edge_color`.
3. **Arbiter Handshake Mapping:**
   - `arb_req` connects directly to the rasterizer's `pixel_valid`.
   - `arb_grant` connects directly to the rasterizer's `pixel_ready`.
   - When the rasterizer pulses `done`, `compute_core` deasserts `busy <= 1'b0` and pulses `done <= 1'b1` for 1 clock cycle.

---

### 2.5 `vertex_rom` (`rtl/vertex_rom.v`)
Dual-model 3D wireframe geometry ROM storing pre-tessellated 3D edges in Q8.8 fixed-point coordinates and 12-bit RGB444 edge colors.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `COLOR_W` | `12` | Edge color width |

#### Port Interface
```verilog
module vertex_rom #(
    parameter COLOR_W = 12
)(
    input  wire               clk,
    input  wire               model_sel,
    input  wire [4:0]         edge_idx,
    output wire [4:0]         num_edges,
    output reg  signed [15:0] v0_x,
    output reg  signed [15:0] v0_y,
    output reg  signed [15:0] v0_z,
    output reg  signed [15:0] v1_x,
    output reg  signed [15:0] v1_y,
    output reg  signed [15:0] v1_z,
    output reg  [COLOR_W-1:0] edge_color
);
```

#### Functional & Data Table Contract
1. **Combinational Edge Count (`num_edges`):**
   - `assign num_edges = (model_sel == 1'b0) ? 5'd16 : 5'd24;`
2. **Synchronous 1-Cycle Read Latency:**
   - On every `posedge clk`, `v0_x/y/z`, `v1_x/y/z`, and `edge_color` register the entry selected by `{model_sel, edge_idx}`. Out-of-range indices return all zeros.
3. **Exact Geometry Tables (Q8.8 Signed Coordinates):**
   - Let `P10 = 16'sd256` (`+1.0`), `M10 = -16'sd256` (`-1.0`), `P15 = 16'sd384` (`+1.5`), `M15 = -16'sd384` (`-1.5`), `P05 = 16'sd128` (`+0.5`), `M05 = -16'sd128` (`-0.5`), `Z0 = 16'sd0` (`0.0`).

#### Model 0 (`model_sel == 1'b0`): 16-Edge Cube + Roof Pyramid (`num_edges = 5'd16`)
- **Vertices:**
  - Back face ($z = -1.0$): $C_0(-1,-1,-1)$, $C_1(+1,-1,-1)$, $C_2(+1,+1,-1)$, $C_3(-1,+1,-1)$
  - Front face ($z = +1.0$): $C_4(-1,-1,+1)$, $C_5(+1,-1,+1)$, $C_6(+1,+1,+1)$, $C_7(-1,+1,+1)$
  - Roof Apex: $A(0, +1.5, 0)$ = `(16'sd0, 16'sd384, 16'sd0)`

| `edge_idx` | Edge Description | `v0_x, v0_y, v0_z` | `v1_x, v1_y, v1_z` | `edge_color` |
| :--- | :--- | :--- | :--- | :--- |
| `5'd0` | Back bottom ($C_0 \to C_1$) | `(-256, -256, -256)` | `( 256, -256, -256)` | `12'h0FF` (Cyan) |
| `5'd1` | Back right ($C_1 \to C_2$) | `( 256, -256, -256)` | `( 256,  256, -256)` | `12'h0FF` (Cyan) |
| `5'd2` | Back top ($C_2 \to C_3$) | `( 256,  256, -256)` | `(-256,  256, -256)` | `12'h0FF` (Cyan) |
| `5'd3` | Back left ($C_3 \to C_0$) | `(-256,  256, -256)` | `(-256, -256, -256)` | `12'h0FF` (Cyan) |
| `5'd4` | Front bottom ($C_4 \to C_5$) | `(-256, -256,  256)` | `( 256, -256,  256)` | `12'hF0F` (Magenta) |
| `5'd5` | Front right ($C_5 \to C_6$) | `( 256, -256,  256)` | `( 256,  256,  256)` | `12'hF0F` (Magenta) |
| `5'd6` | Front top ($C_6 \to C_7$) | `( 256,  256,  256)` | `(-256,  256,  256)` | `12'hF0F` (Magenta) |
| `5'd7` | Front left ($C_7 \to C_4$) | `(-256,  256,  256)` | `(-256, -256,  256)` | `12'hF0F` (Magenta) |
| `5'd8` | Pillar BL ($C_0 \to C_4$) | `(-256, -256, -256)` | `(-256, -256,  256)` | `12'hFF0` (Yellow) |
| `5'd9` | Pillar BR ($C_1 \to C_5$) | `( 256, -256, -256)` | `( 256, -256,  256)` | `12'hFF0` (Yellow) |
| `5'd10` | Pillar TR ($C_2 \to C_6$) | `( 256,  256, -256)` | `( 256,  256,  256)` | `12'hFF0` (Yellow) |
| `5'd11` | Pillar TL ($C_3 \to C_7$) | `(-256,  256, -256)` | `(-256,  256,  256)` | `12'hFF0` (Yellow) |
| `5'd12` | Roof BL ($C_3 \to A$) | `(-256,  256, -256)` | `(   0,  384,    0)` | `12'h0F0` (Green) |
| `5'd13` | Roof BR ($C_2 \to A$) | `( 256,  256, -256)` | `(   0,  384,    0)` | `12'h0F0` (Green) |
| `5'd14` | Roof FR ($C_6 \to A$) | `( 256,  256,  256)` | `(   0,  384,    0)` | `12'h0F0` (Green) |
| `5'd15` | Roof FL ($C_7 \to A$) | `(-256,  256,  256)` | `(   0,  384,    0)` | `12'h0F0` (Green) |

#### Model 1 (`model_sel == 1'b1`): 24-Edge Octahedron + Inner Cube (`num_edges = 5'd24`)
- **Outer Octahedron Vertices (12 edges, indices `0..11`, radius `1.5 = 384`):**
  - $O_{px}(+384, 0, 0)$, $O_{nx}(-384, 0, 0)$, $O_{py}(0, +384, 0)$, $O_{ny}(0, -384, 0)$, $O_{pz}(0, 0, +384)$, $O_{nz}(0, 0, -384)$
- **Inner Cube Vertices (12 edges, indices `12..23`, half-side `0.5 = 128`):**
  - Back ($z = -128$): $I_0(-128,-128,-128)$, $I_1(+128,-128,-128)$, $I_2(+128,+128,-128)$, $I_3(-128,+128,-128)$
  - Front ($z = +128$): $I_4(-128,-128,+128)$, $I_5(+128,-128,+128)$, $I_6(+128,+128,+128)$, $I_7(-128,+128,+128)$

| `edge_idx` | Edge Description | `v0_x, v0_y, v0_z` | `v1_x, v1_y, v1_z` | `edge_color` |
| :--- | :--- | :--- | :--- | :--- |
| `5'd0` | Oct Top-Right ($O_{py} \to O_{px}$) | `(   0,  384,    0)` | `( 384,    0,    0)` | `12'hF80` (Orange) |
| `5'd1` | Oct Top-Left ($O_{py} \to O_{nx}$) | `(   0,  384,    0)` | `(-384,    0,    0)` | `12'hF80` (Orange) |
| `5'd2` | Oct Top-Front ($O_{py} \to O_{pz}$) | `(   0,  384,    0)` | `(   0,    0,  384)` | `12'hF80` (Orange) |
| `5'd3` | Oct Top-Back ($O_{py} \to O_{nz}$) | `(   0,  384,    0)` | `(   0,    0, -384)` | `12'hF80` (Orange) |
| `5'd4` | Oct Bot-Right ($O_{ny} \to O_{px}$) | `(   0, -384,    0)` | `( 384,    0,    0)` | `12'hF08` (Rose) |
| `5'd5` | Oct Bot-Left ($O_{ny} \to O_{nx}$) | `(   0, -384,    0)` | `(-384,    0,    0)` | `12'hF08` (Rose) |
| `5'd6` | Oct Bot-Front ($O_{ny} \to O_{pz}$) | `(   0, -384,    0)` | `(   0,    0,  384)` | `12'hF08` (Rose) |
| `5'd7` | Oct Bot-Back ($O_{ny} \to O_{nz}$) | `(   0, -384,    0)` | `(   0,    0, -384)` | `12'hF08` (Rose) |
| `5'd8` | Oct Eq-FR ($O_{px} \to O_{pz}$) | `( 384,    0,    0)` | `(   0,    0,  384)` | `12'h0F8` (Mint) |
| `5'd9` | Oct Eq-FL ($O_{pz} \to O_{nx}$) | `(   0,    0,  384)` | `(-384,    0,    0)` | `12'h0F8` (Mint) |
| `5'd10` | Oct Eq-BL ($O_{nx} \to O_{nz}$) | `(-384,    0,    0)` | `(   0,    0, -384)` | `12'h0F8` (Mint) |
| `5'd11` | Oct Eq-BR ($O_{nz} \to O_{px}$) | `(   0,    0, -384)` | `( 384,    0,    0)` | `12'h0F8` (Mint) |
| `5'd12` | Inner Back Bot ($I_0 \to I_1$) | `(-128, -128, -128)` | `( 128, -128, -128)` | `12'hFFF` (White) |
| `5'd13` | Inner Back Right ($I_1 \to I_2$) | `( 128, -128, -128)` | `( 128,  128, -128)` | `12'hFFF` (White) |
| `5'd14` | Inner Back Top ($I_2 \to I_3$) | `( 128,  128, -128)` | `(-128,  128, -128)` | `12'hFFF` (White) |
| `5'd15` | Inner Back Left ($I_3 \to I_0$) | `(-128,  128, -128)` | `(-128, -128, -128)` | `12'hFFF` (White) |
| `5'd16` | Inner Front Bot ($I_4 \to I_5$) | `(-128, -128,  128)` | `( 128, -128,  128)` | `12'h8CF` (Sky Blue) |
| `5'd17` | Inner Front Right ($I_5 \to I_6$) | `( 128, -128,  128)` | `( 128,  128,  128)` | `12'h8CF` (Sky Blue) |
| `5'd18` | Inner Front Top ($I_6 \to I_7$) | `( 128,  128,  128)` | `(-128,  128,  128)` | `12'h8CF` (Sky Blue) |
| `5'd19` | Inner Front Left ($I_7 \to I_4$) | `(-128,  128,  128)` | `(-128, -128,  128)` | `12'h8CF` (Sky Blue) |
| `5'd20` | Inner Pillar BL ($I_0 \to I_4$) | `(-128, -128, -128)` | `(-128, -128,  128)` | `12'hFF8` (Light Yellow) |
| `5'd21` | Inner Pillar BR ($I_1 \to I_5$) | `( 128, -128, -128)` | `( 128, -128,  128)` | `12'hFF8` (Light Yellow) |
| `5'd22` | Inner Pillar TR ($I_2 \to I_6$) | `( 128,  128, -128)` | `( 128,  128,  128)` | `12'hFF8` (Light Yellow) |
| `5'd23` | Inner Pillar TL ($I_3 \to I_7$) | `(-128,  128, -128)` | `(-128,  128,  128)` | `12'hFF8` (Light Yellow) |

---

### 2.6 `core_dispatcher` (`rtl/core_dispatcher.v`)
Frame-level controller managing angle accumulation, optional 4-bank parallel framebuffer clearing (`0 .. BANK_DEPTH-1`), and dynamic work-stealing edge dispatch across `NUM_CORES` parallel compute cores.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `NUM_CORES` | `4` | Number of parallel `compute_core` instances |
| `COLOR_W` | `12` | RGB444 color width |
| `BANK_DEPTH` | `76800` | Addresses per bank (`(640*480)/4 = 76800`) |

#### Port Interface
```verilog
module core_dispatcher #(
    parameter NUM_CORES  = 4,
    parameter COLOR_W    = 12,
    parameter BANK_DEPTH = 76800
)(
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     render_trigger,
    input  wire                     auto_rotate,
    input  wire [5:0]               rot_btn,
    input  wire signed [15:0]       init_angle_x,
    input  wire signed [15:0]       init_angle_y,
    input  wire signed [15:0]       init_angle_z,
    input  wire                     clear_en,
    input  wire [4:0]               num_edges,
    output reg  [4:0]               rom_edge_idx,
    input  wire signed [15:0]       rom_v0_x,
    input  wire signed [15:0]       rom_v0_y,
    input  wire signed [15:0]       rom_v0_z,
    input  wire signed [15:0]       rom_v1_x,
    input  wire signed [15:0]       rom_v1_y,
    input  wire signed [15:0]       rom_v1_z,
    input  wire [COLOR_W-1:0]       rom_edge_color,
    output reg                      fb_clear_we,
    output reg  [16:0]              fb_clear_addr,
    input  wire [NUM_CORES-1:0]     core_busy,
    output reg  [NUM_CORES-1:0]     core_start,
    output reg  signed [15:0]       dispatch_v0_x,
    output reg  signed [15:0]       dispatch_v0_y,
    output reg  signed [15:0]       dispatch_v0_z,
    output reg  signed [15:0]       dispatch_v1_x,
    output reg  signed [15:0]       dispatch_v1_y,
    output reg  signed [15:0]       dispatch_v1_z,
    output reg  [COLOR_W-1:0]       dispatch_color,
    output reg  signed [15:0]       angle_x,
    output reg  signed [15:0]       angle_y,
    output reg  signed [15:0]       angle_z,
    output reg                      frame_busy,
    output reg                      frame_done
);
```

#### Functional & FSM Contract
1. **Reset Initialization:**
   - On `!rst_n`, `angle_x <= init_angle_x`, `angle_y <= init_angle_y`, `angle_z <= init_angle_z`.
2. **Trigger & Angle Update (on `render_trigger` when `!frame_busy`):**
   - `frame_busy <= 1'b1`, `frame_done <= 1'b0`.
   - Angle increments applied once per frame trigger:
     - Manual buttons `rot_btn[5:0]` step by `16'sd512` ($\approx 2.8125^\circ$):
       - `rot_btn[0]`: `angle_x + 16'sd512`, `rot_btn[1]`: `angle_x - 16'sd512`
       - `rot_btn[2]`: `angle_y + 16'sd512`, `rot_btn[3]`: `angle_y - 16'sd512`
       - `rot_btn[4]`: `angle_z + 16'sd512`, `rot_btn[5]`: `angle_z - 16'sd512`
     - If `auto_rotate == 1'b1`: additionally increment `angle_x` by `16'sd180`, `angle_y` by `16'sd310`, `angle_z` by `16'sd95`.
3. **Optional Framebuffer Clear (`clear_en`):**
   - If `clear_en == 1'b1`, asserts `fb_clear_we <= 1'b1` and sweeps `fb_clear_addr` from `17'd0` to `BANK_DEPTH - 1` (`76799`), clearing all 4 BRAM banks in parallel in `BANK_DEPTH` clock cycles, then deasserts `fb_clear_we <= 1'b0`.
   - If `clear_en == 1'b0`, skips directly to edge dispatch.
4. **Dynamic Edge Dispatch (`0 .. num_edges - 1`):**
   - For each edge index `rom_edge_idx`:
     - Presents `rom_edge_idx` to `vertex_rom` and waits 1 cycle for synchronous ROM outputs (`rom_v0_*`, `rom_v1_*`, `rom_edge_color`).
     - Searches for the lowest-indexed idle core $c \in [0, \text{NUM\_CORES}-1]$ where `core_busy[c] == 1'b0` (and not started on the immediately preceding cycle).
     - Latches `rom_v0_*`, `rom_v1_*`, `rom_edge_color` onto `dispatch_v0_*`, `dispatch_v1_*`, `dispatch_color` and pulses `core_start[c] <= 1'b1` for 1 cycle, advancing to the next edge.
5. **Frame Drain & Completion:**
   - After all `num_edges` edges have been dispatched, waits until all cores are idle (`core_busy == {NUM_CORES{1'b0}}` and `core_start == {NUM_CORES{1'b0}}`).
   - Deasserts `frame_busy <= 1'b0` and pulses `frame_done <= 1'b1` for 1 clock cycle.

---

### 2.7 `memory_arbiter` (`rtl/memory_arbiter.v`)
4-bank interleaved crossbar and independent per-bank round-robin arbiter allowing up to 4 concurrent conflict-free pixel writes per clock cycle.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `NUM_CORES` | `4` | Number of requesting compute cores |
| `COLOR_W` | `12` | Pixel color bit-width |

#### Port Interface
```verilog
module memory_arbiter #(
    parameter NUM_CORES = 4,
    parameter COLOR_W   = 12
)(
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire [NUM_CORES-1:0]         core_req,
    input  wire [NUM_CORES*10-1:0]      core_pixel_x,
    input  wire [NUM_CORES*9-1:0]       core_pixel_y,
    input  wire [NUM_CORES*COLOR_W-1:0] core_pixel_color,
    output reg  [NUM_CORES-1:0]         core_grant,
    output reg  [3:0]                   bank_we,
    output reg  [4*17-1:0]              bank_waddr,
    output reg  [4*COLOR_W-1:0]         bank_wdata
);
```

#### Functional & Arbitration Contract
1. **2x2 Spatial Bank Mapping & Multiplierless Address Calculation:**
   For core $c \in [0, \text{NUM\_CORES}-1]$ with coordinates `px = core_pixel_x[c*10 +: 10]` and `py = core_pixel_y[c*9 +: 9]`:
   - **Bank ID (`2'b00`..`2'b11`):**
     $$\text{bank\_id}[c] = \{\text{py}[0], \text{px}[0]\}$$
   - **Bank Intra-Address (`17-bit`, range `0 .. 76799`):**
     Since each bank stores $320 \times 240 = 76800$ pixels and $320 = 256 + 64 = (1 \ll 8) + (1 \ll 6)$:
     $$\text{half\_y} = \text{py}[8:1], \quad \text{half\_x} = \text{px}[9:1]$$
     $$\text{bank\_addr}[c] = (\text{half\_y} \ll 8) + (\text{half\_y} \ll 6) + \text{half\_x}$$
2. **Per-Bank Round-Robin State (`rr_ptr_bus[15:0]`):**
   - Expose or maintain `reg [15:0] rr_ptr_bus` packing four 4-bit round-robin priority pointers (`rr_ptr_bus[b*4 +: 4]` for bank $b \in \{0, 1, 2, 3\}$).
   - On `!rst_n`, `rr_ptr_bus <= 16'd0` (all 4 bank pointers initialized to `0`).
   - For each bank $b \in \{0, 1, 2, 3\}$ independently:
     - Scan offsets $k = 0 \dots \text{NUM\_CORES}-1$: candidate core $c = (\text{rr\_ptr}[b] + k) \pmod{\text{NUM\_CORES}}$.
     - The first candidate $c$ with `core_req[c] == 1'b1` and `bank_id[c] == b` wins bank $b$.
     - Assert `core_grant[winner] = 1'b1`, `bank_we[b] = 1'b1`, `bank_waddr[b*17 +: 17] = bank_addr[winner]`, `bank_wdata[b*COLOR_W +: COLOR_W] = core_pixel_color[winner*COLOR_W +: COLOR_W]`.
     - Note: Combinational grant (`core_grant`, `bank_we`, `bank_waddr`, `bank_wdata`) responds in the same cycle so `line_rasterizer` sees `pixel_ready` immediately without dead cycles; on `posedge clk`, if bank $b$ granted to `winner`, update `rr_ptr_bus[b*4 +: 4] <= (winner + 1) % NUM_CORES`.

---

### 2.8 `framebuffer_bram` (`rtl/framebuffer_bram.v`)
4-bank dual-port synchronous Block RAM framebuffer ($4 \times 76,800 \times 12\text{-bit} = 307,200$ pixels).

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `COLOR_W` | `12` | Pixel color bit-width |
| `BANK_DEPTH` | `76800` | Words per bank (`320 * 240`) |

#### Port Interface
```verilog
module framebuffer_bram #(
    parameter COLOR_W    = 12,
    parameter BANK_DEPTH = 76800
)(
    input  wire                 clk_sys,
    input  wire                 clk_vga,
    input  wire                 clear_we,
    input  wire [16:0]          clear_addr,
    input  wire [3:0]           bank_we,
    input  wire [4*17-1:0]      bank_waddr,
    input  wire [4*COLOR_W-1:0] bank_wdata,
    input  wire [9:0]           vga_x,
    input  wire [8:0]           vga_y,
    output reg  [COLOR_W-1:0]   vga_pixel_data
);
```

#### Functional & Memory Contract
1. **4 Independent Dual-Port BRAM Banks:**
   - Instantiates 4 memory arrays `mem0`, `mem1`, `mem2`, `mem3` (or generated instances with `mem[0:BANK_DEPTH-1]`), each of depth `BANK_DEPTH` and width `COLOR_W`, initialized to `0` for simulation.
2. **Port A — System Write / Parallel Clear (`posedge clk_sys`):**
   - For each bank $b \in \{0, 1, 2, 3\}$:
     - If `clear_we == 1'b1`: write `{COLOR_W{1'b0}}` to `clear_addr` in all 4 banks simultaneously.
     - Else if `bank_we[b] == 1'b1`: write `bank_wdata[b*COLOR_W +: COLOR_W]` to `bank_waddr[b*17 +: 17]` in bank $b$.
3. **Port B — Synchronous 1-Cycle VGA Read (`posedge clk_vga`):**
   - Computes `vga_bank = {vga_y[0], vga_x[0]}` and `vga_addr = (vga_y[8:1] << 8) + (vga_y[8:1] << 6) + vga_x[9:1]`.
   - On `posedge clk_vga`, reads the addressed word from the selected bank so `vga_pixel_data` is valid 1 `clk_vga` cycle after `(vga_x, vga_y)` is presented.

---

### 2.9 `clock_gen` (`rtl/clock_gen.v`)
Pixel clock divider and cross-domain VSync rising-edge synchronizer.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `DIV_FACTOR` | `2` | System-to-VGA clock division ratio (`50 MHz -> 25 MHz`) |

#### Port Interface
```verilog
module clock_gen #(
    parameter DIV_FACTOR = 2
)(
    input  wire clk_sys,
    input  wire rst_n,
    input  wire vga_vsync_async,
    output reg  clk_vga,
    output reg  pix_stb,
    output reg  vsync_rising_sys
);
```

#### Functional Contract
1. **Clock Division:**
   - For `DIV_FACTOR == 2`, `clk_vga` toggles every `posedge clk_sys` (`25 MHz` square wave from `50 MHz` `clk_sys`), and `pix_stb` pulses high for 1 `clk_sys` cycle on each rising transition of `clk_vga`. For general `DIV_FACTOR >= 2`, divides `clk_sys` by `DIV_FACTOR`.
2. **CDC VSync Synchronizer:**
   - Synchronizes `vga_vsync_async` into the `clk_sys` domain using a 3-stage flip-flop chain and outputs a 1-cycle high pulse on `vsync_rising_sys` when a rising edge (`0 -> 1`) is detected.

---

### 2.10 `vga_controller` (`rtl/vga_controller.v`)
Industry-standard VESA 640x480 @ 60 Hz display timing generator with 1-cycle pipeline alignment for synchronous BRAM readback.

#### Port Interface
```verilog
module vga_controller (
    input  wire        clk_vga,
    input  wire        rst_n,
    output wire [9:0]  fb_read_x,
    output wire [8:0]  fb_read_y,
    input  wire [11:0] fb_pixel_in,
    output reg         vga_hsync,
    output reg         vga_vsync,
    output reg  [3:0]  vga_r,
    output reg  [3:0]  vga_g,
    output reg  [3:0]  vga_b,
    output reg         video_active,
    output reg         frame_tick
);
```

#### Exact Timing & Alignment Contract
1. **Horizontal Timing (Total = `800` `clk_vga` cycles per line, counter `h_cnt = 0 .. 799`):**
   - Active video: `0 .. 639` (`640` pixels)
   - Front porch: `640 .. 655` (`16` clocks)
   - Sync pulse (active-low `vga_hsync == 0`): `656 .. 751` (`96` clocks)
   - Back porch: `752 .. 799` (`48` clocks)
2. **Vertical Timing (Total = `525` lines per frame, counter `v_cnt = 0 .. 524`):**
   - Active video: `0 .. 479` (`480` lines)
   - Front porch: `480 .. 489` (`10` lines)
   - Sync pulse (active-low `vga_vsync == 0`): `490 .. 491` (`2` lines)
   - Back porch: `492 .. 524` (`33` lines)
3. **1-Cycle BRAM Read Pipeline Alignment:**
   - `fb_read_x = (h_cnt < 640) ? h_cnt : 10'd0`
   - `fb_read_y = (v_cnt < 480) ? v_cnt[8:0] : 9'd0`
   - Because `framebuffer_bram` registers `vga_pixel_data` on `posedge clk_vga` (1-cycle latency), `vga_hsync`, `vga_vsync`, and `video_active` are registered by 1 `clk_vga` cycle so that `vga_r`, `vga_g`, `vga_b`, `vga_hsync`, `vga_vsync`, and `video_active` align on the exact same clock edge with `fb_pixel_in`.
   - When `video_active` is low (blanking interval), `vga_r`, `vga_g`, and `vga_b` **MUST** output `4'h0` (`0`).
   - `frame_tick` pulses high for 1 `clk_vga` cycle at the start of vertical blanking (`h_cnt == 0 && v_cnt == 480`).

---

### 2.11 `top` (`rtl/top.v`)
Full system integration wrapper connecting `clock_gen`, `vertex_rom`, `core_dispatcher`, `NUM_CORES` parallel instances of `compute_core`, `memory_arbiter`, `framebuffer_bram`, and `vga_controller`.

#### Parameters
| Parameter | Default | Description |
| :--- | :--- | :--- |
| `NUM_CORES` | `4` | Parallel compute cores (`4` or `8`) |
| `COLOR_W` | `12` | RGB444 color depth |
| `CORDIC_STAGES` | `12` | CORDIC iterations per axis |
| `CLK_DIV` | `2` | Clock divider factor (`clk_sys -> clk_vga`) |
| `BANK_DEPTH` | `76800` | Words per framebuffer BRAM bank |
| `INIT_ANGLE_X` | `16'sd2048` | Default X Euler angle (`+11.25 deg`) |
| `INIT_ANGLE_Y` | `16'sd4096` | Default Y Euler angle (`+22.50 deg`) |
| `INIT_ANGLE_Z` | `16'sd1024` | Default Z Euler angle (`+5.625 deg`) |

#### Port Interface
```verilog
module top #(
    parameter NUM_CORES     = 4,
    parameter COLOR_W       = 12,
    parameter CORDIC_STAGES = 12,
    parameter CLK_DIV       = 2,
    parameter BANK_DEPTH    = 76800,
    parameter signed [15:0] INIT_ANGLE_X = 16'sd2048,
    parameter signed [15:0] INIT_ANGLE_Y = 16'sd4096,
    parameter signed [15:0] INIT_ANGLE_Z = 16'sd1024
)(
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire [5:0]           btn_rot,
    input  wire                 btn_render,
    input  wire                 sw_auto_rot,
    input  wire                 sw_model_sel,
    input  wire                 sw_clear_en,
    output wire                 vga_hsync,
    output wire                 vga_vsync,
    output wire [3:0]           vga_r,
    output wire [3:0]           vga_g,
    output wire [3:0]           vga_b,
    output wire                 vga_video_active,
    output wire                 frame_busy,
    output wire                 frame_done,
    output wire [NUM_CORES-1:0] cores_active_led
);
```

#### Integration Rules
- `render_trigger` into `core_dispatcher` is driven by `btn_render | (sw_auto_rot & vsync_rising_sys)`.
- `cores_active_led` reflects `core_busy[NUM_CORES-1:0]`.
- `vga_video_active` connects to `video_active` of `vga_controller`.

---

**Signed off by:** Onyx (`onyx-prime`) — Subject-Matter Expert, Digital Hardware & 3D Graphics Pipeline Architecture.

---

## 3. Optimus Phase 1 Contract Freeze & Binding Clarifications

Following Megatron's Phase 1 adversarial review (`docs/PHASE1_REVIEW.md`), Optimus resolves all cross-document discrepancies (`docs/PLAN.md` vs. `docs/BUDGET_ANALYSIS.md` vs. `INTERFACES.md`) and freezes `INTERFACES.md` with the following **mandatory binding rules** for both Ratchet (RTL) and Blackout (independent testbenches):

1. **Authoritative Port & Parameter Names (`CRITICAL-4`):**
   - `INTERFACES.md` Section 2 is the **sole authoritative specification** for module names, port names, port widths, and parameter names. Do **not** instantiate undocumented parameters (`FIXED_W`, `FRAC_BITS`) or legacy port names from `docs/PLAN.md`.
2. **`line_rasterizer` Signed Error Width & Single-Pixel Rule (`CRITICAL-1`, `MEDIUM-9`):**
   - Internal `dx`, `dy`, `err`, and `e2 = err <<< 1` **MUST** use at least **`signed [13:0]`** (14-bit signed) so `e2` never overflows across any 10-bit coordinate input `[0..1023]`.
   - A line from `(x0, y0)` to `(x1, y1)` always emits $\max(|x_1 - x_0|, |y_1 - y_0|) + 1$ pixels inclusive of both endpoints. A degenerate line `(x0 == x1) && (y0 == y1)` emits **1 pixel** and still requires `pixel_valid && pixel_ready` before asserting `done`.
3. **`cordic_rotator` Axis Order, Quadrant Pre-Rotation & Tolerance (`CRITICAL-2`):**
   - Sequential 3D Euler order is strictly **Axis 0 ($R_x$ on `(y, z)` by `angle_x`) $\to$ Axis 1 ($R_y$ on `(x, z')` by `angle_y` with `(u, v) = (x, z')`) $\to$ Axis 2 ($R_z$ on `(x', y')` by `angle_z`)**.
   - Internal datapath uses `signed [19:0]` with sign-extended pre-rotation so `-16'sd32768` never overflows.
   - Testbench tolerance against floating-point $\sin/\cos$: `<= 12` Q8.8 LSBs (`~0.047` units) for unit-scale vectors (`|v| <= 256`) and `<= 16` LSBs for `|v| <= 384`, or `0 LSB` against the bit-exact integer reference model in Section 2.1.
4. **`vga_controller` & `framebuffer_bram` 1-Cycle Read Pipeline Alignment (`CRITICAL-3`):**
   - `framebuffer_bram` registers both `vga_bank_sel_d1 <= {vga_y[0], vga_x[0]}` and each bank's `dout_b <= mem[vga_bank_addr]` on `posedge clk_vga`, and muxes `vga_pixel_data = bank_dout[vga_bank_sel_d1]` combinationally (total 1-cycle read latency from `(vga_x, vga_y)` to `vga_pixel_data`).
   - `vga_controller` registers `vga_hsync`, `vga_vsync`, and `video_active` by **1 `clk_vga` cycle** from `h_cnt`/`v_cnt`, and drives `vga_r = video_active ? fb_pixel_in[11:8] : 4'h0` (and similarly `vga_g`, `vga_b`) **combinationally** from the 1-cycle registered `video_active` and `fb_pixel_in`, so `vga_hsync`, `vga_vsync`, `video_active`, and `vga_r/g/b` are all aligned on the exact same `clk_vga` edge!
5. **`depth_projector` 17-Bit Signed `z_sum` & 10-Bit Divider Saturation (`HIGH-5`):**
   - Compute `z_sum = $signed({z_in[15], z_in}) + $signed({1'b0, CAM_DIST_Q})` in `signed [16:0]` before clamping to `MIN_Z_Q`, and saturate `quot_x` / `quot_y` to `10'd1023` if `(|coord| << 9) >= (z_eff << 10)` before running the 10-bit restoring shift-subtract divider (`bit_idx = 9` down to `0`, floor truncation).
6. **`core_dispatcher` & `compute_core` Handshake (`HIGH-6`, `MEDIUM-10`):**
   - `core_dispatcher` transitions `ST_DISPATCH -> ST_ROM_FETCH` (at least 2 cycles between consecutive dispatches) or checks `!core_busy[i] && !core_start[i]` so it never double-dispatches to the same core on back-to-back cycles, and waits until `(core_busy == 0) && (core_start == 0)` in `ST_WAIT_ALL` before asserting `frame_done`.
   - Testbenches synchronize on `arb_req`/`arb_grant` and `done` rather than hardcoding 96 vs. 108 setup cycles.
7. **Zero `-Wall` Warnings (`HIGH-7`):**
   - Use packed vectors (`rr_ptr_bus`, `cbank_bus`, `caddr_bus`, `bank_dout_bus`) inside `@(*)` blocks so `iverilog -g2012 -Wall` produces **zero warnings**.
8. **`clock_gen` General `DIV_FACTOR` & `vsync_rising_sys` (`HIGH-8`):**
   - Count `0 .. (DIV_FACTOR - 1)`: set `clk_vga <= (div_cnt < (DIV_FACTOR / 2))` and pulse `pix_stb` high for 1 `clk_sys` cycle per `DIV_FACTOR` cycles (`div_cnt == 0`).
   - Synchronize `vga_vsync_async` through a 3-FF chain `vsync_sync[2:0]` (reset to `3'b000` on `!rst_n`) and pulse `vsync_rising_sys` for 1 `clk_sys` cycle on a `0 -> 1` transition (`vsync_sync[1] && !vsync_sync[2]`).

**Contract Frozen by:** Optimus (`optimus`) — Principal Investigator.
