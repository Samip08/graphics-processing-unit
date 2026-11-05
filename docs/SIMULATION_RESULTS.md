# Phase 3 Verification & Simulation Results (`docs/SIMULATION_RESULTS.md`)

**Project:** Multi-Core FPGA 3D Wireframe Graphics Accelerator  
**Verification Engineer:** Blackout (`blackout` — Reliability & Verification Specialist)  
**Target Standard:** IEEE 1364-2005 / IEEE 1800-2012 (`/c/iverilog/bin/iverilog -g2012 -Wall`, `/c/iverilog/bin/vvp`)  
**Contract Reference:** `INTERFACES.md` (Sections 1, 2, and Section 3 Binding Clarifications)  
**Date:** 2026-11-05

---

## 1. Executive Summary

All **11 self-checking Verilog-2012 golden-reference testbenches** (`10` unit testbenches + `1` full-system multi-core comparison testbench `tb_top`) were compiled and executed against the synthesizable RTL (`rtl/*.v`):

- **Compilation Status:** **11 / 11 PASSED (`0` errors, `0` warnings under `-g2012 -Wall`)**
- **Simulation Status:** **11 / 11 PASSED (`90` PASS assertions including Phase 4 `LOW-1`, `LOW-2`, and `LOW-3` corner-case checks, `0` FAIL / `$fatal` assertions)**
- **RTL Modifications Required:** **`0`** (no RTL bugs found; all 11 `rtl/*.v` modules passed contract verification unmodified)
- **4-Core vs. 8-Core System Scaling (`tb_top`):**
  - **Model 0 (16-Edge Cube + Roof Pyramid, `sw_clear_en = 0`):**
    - `cycles_4c = 1,554` cycles vs. `cycles_8c = 1,144` cycles (**`1.358x` end-to-end speedup**, saving `410` cycles; `cycles_8c < cycles_4c` verified).
    - `writes_4c = 2,984` non-zero wireframe pixels vs. `writes_8c = 2,984` non-zero wireframe pixels (**`0 / 307,200` wireframe geometry mismatches** across the entire `640x480` framebuffer; `7` shared-vertex pixels differ only in last-writer-wins edge color order between 4-core and 8-core wave scheduling).
  - **Model 1 (24-Edge Octahedron + Inner Cube, `sw_clear_en = 1` including `76,800`-cycle 4-bank parallel BRAM clear):**
    - `cycles_4c = 78,725` total cycles (`1,925` compute cycles + `76,800` clear cycles) vs. `cycles_8c = 78,082` total cycles (`1,282` compute cycles + `76,800` clear cycles) (**`1.502x` compute speedup**, saving `643` cycles; `cycles_8c < cycles_4c` verified).
    - `writes_4c = 3,487` non-zero wireframe pixels vs. `writes_8c = 3,487` non-zero wireframe pixels (**`0 / 307,200` wireframe geometry mismatches** across the entire `640x480` framebuffer; `2` shared-vertex pixels differ only in last-writer-wins edge color order).
- **Rendered Framebuffer Artifacts Exported:**
  - `.arkenos/frame_model0_4core.ppm` $\to$ `.arkenos/artifacts/render_model0_4core.png` (`640x480` RGB PNG, `3,669` bytes)
  - `.arkenos/frame_model0_8core.ppm` $\to$ `.arkenos/artifacts/render_model0_8core.png` (`640x480` RGB PNG, `3,680` bytes)
  - `.arkenos/frame_model1_8core.ppm` $\to$ `.arkenos/artifacts/render_model1_8core.png` (`640x480` RGB PNG, `5,219` bytes)

---

## 2. Testbench Summary Matrix

| # | Testbench | DUT Module(s) Tested | `-Wall` Warnings | PASS Checks | FAIL Checks | Sim Time (`1ps`) | Status |
| :- | :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| 1 | `tb/tb_clock_gen.v` | `rtl/clock_gen.v` (`DIV_FACTOR=2,4`) | `0` | `5` | `0` | `2,591,000` | **PASS** |
| 2 | `tb/tb_cordic_rotator.v` | `rtl/cordic_rotator.v` (`STAGES=12`) | `0` | `18` | `0` | `17,091,000` | **PASS** |
| 3 | `tb/tb_depth_projector.v` | `rtl/depth_projector.v` | `0` | `15` | `0` | `3,731,000` | **PASS** |
| 4 | `tb/tb_line_rasterizer.v` | `rtl/line_rasterizer.v` | `0` | `17` | `0` | `44,591,000` | **PASS** |
| 5 | `tb/tb_compute_core.v` | `rtl/compute_core.v` + sub-blocks | `0` | `5` | `0` | `26,991,000` | **PASS** |
| 6 | `tb/tb_vertex_rom.v` | `rtl/vertex_rom.v` (Models 0 & 1) | `0` | `3` | `0` | `1,291,000` | **PASS** |
| 7 | `tb/tb_core_dispatcher.v` | `rtl/core_dispatcher.v` | `0` | `5` | `0` | `1,540,531,000` | **PASS** |
| 8 | `tb/tb_memory_arbiter.v` | `rtl/memory_arbiter.v` (`4c` & `8c`) | `0` | `5` | `0` | `1,400,000` | **PASS** |
| 9 | `tb/tb_framebuffer_bram.v` | `rtl/framebuffer_bram.v` | `0` | `5` | `0` | `981,000` | **PASS** |
| 10 | `tb/tb_vga_controller.v` | `rtl/vga_controller.v` | `0` | `4` | `0` | `16,800,141,000` | **PASS** |
| 11 | `tb/tb_top.v` | `rtl/top.v` (`NUM_CORES=4` & `8`) | `0` | `8` | `0` | `65,753,731,000` | **PASS** |
| **Total** | **11 Testbenches** | **All 11 RTL Modules (`rtl/*.v`)** | **`0`** | **`90`** | **`0`** | — | **100% PASS** |

---

## 3. Exact Compilation Commands & Transcripts per Testbench

### 3.1 `tb_clock_gen` (`rtl/clock_gen.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_clock_gen -o .arkenos/sim/tb_clock_gen.vvp rtl/clock_gen.v tb/tb_clock_gen.v
/c/iverilog/bin/vvp .arkenos/sim/tb_clock_gen.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_clock_gen (DIV_FACTOR=2, DIV_FACTOR=4)   
==================================================
PASS [Test 1]: Reset state verified for DIV_FACTOR=2 and DIV_FACTOR=4.
PASS [Test 2]: DIV_FACTOR=2 duty cycle (50/100) and single-cycle pix_stb (50/100) verified.
PASS [Test 3]: DIV_FACTOR=4 duty cycle (50/100) and single-cycle pix_stb (25/100) verified.
PASS [Test 4]: 3-FF CDC vsync_rising_sys single-cycle pulse & latency=3 verified.
PASS: tb_clock_gen ALL TESTS PASSED.
tb/tb_clock_gen.v:172: $finish called at 2591000 (1ps)
```

---

### 3.2 `tb_cordic_rotator` (`rtl/cordic_rotator.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_cordic_rotator -o .arkenos/sim/tb_cordic_rotator.vvp rtl/cordic_rotator.v tb/tb_cordic_rotator.v
/c/iverilog/bin/vvp .arkenos/sim/tb_cordic_rotator.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_cordic_rotator (All Quadrants & 3-Axis)  
==================================================
PASS [Identity_0deg]: in=(256,0,0) ang=(0,0,0) -> out=(257,1,0) [int_err=0 LSB, trig_err=1/12 LSB, cyc=48]
PASS [Rz_+45deg]: in=(256,0,0) ang=(0,0,8192) -> out=(180,180,0) [int_err=0 LSB, trig_err=1/12 LSB, cyc=48]
PASS [Rz_+90deg]: in=(256,0,0) ang=(0,0,16384) -> out=(1,257,0) [int_err=0 LSB, trig_err=1/12 LSB, cyc=48]
PASS [Rz_-90deg]: in=(256,0,0) ang=(0,0,-16384) -> out=(-4,-258,0) [int_err=0 LSB, trig_err=4/12 LSB, cyc=48]
PASS [Rz_+135deg]: in=(256,0,0) ang=(0,0,24576) -> out=(-183,180,0) [int_err=0 LSB, trig_err=2/12 LSB, cyc=48]
PASS [Rz_-135deg]: in=(256,0,0) ang=(0,0,-24576) -> out=(-182,-184,0) [int_err=0 LSB, trig_err=3/12 LSB, cyc=48]
PASS [Rz_-180deg_m32768]: in=(256,-128,64) ang=(0,0,-32768) -> out=(-258,129,63) [int_err=0 LSB, trig_err=2/12 LSB, cyc=48]
PASS [Rx_+90deg]: in=(0,256,0) ang=(16384,0,0) -> out=(-5,2,260) [int_err=0 LSB, trig_err=5/12 LSB, cyc=48]
PASS [Rx_-135deg]: in=(0,256,0) ang=(-24576,0,0) -> out=(-7,-180,-183) [int_err=0 LSB, trig_err=7/12 LSB, cyc=48]
PASS [Rx_-180deg_m32768]: in=(0,256,-256) ang=(-32768,0,0) -> out=(-6,-259,258) [int_err=0 LSB, trig_err=6/12 LSB, cyc=48]
PASS [Ry_+45deg]: in=(256,0,0) ang=(0,8192,0) -> out=(179,0,180) [int_err=0 LSB, trig_err=2/12 LSB, cyc=48]
PASS [Ry_+135deg]: in=(0,0,256) ang=(0,24576,0) -> out=(-187,-3,-184) [int_err=0 LSB, trig_err=6/12 LSB, cyc=48]
PASS [Ry_-180deg_m32768]: in=(-256,0,256) ang=(0,-32768,0) -> out=(250,-4,-259) [int_err=0 LSB, trig_err=6/12 LSB, cyc=48]
PASS [Euler_InitAngles_Cube]: in=(256,-256,256) ang=(2048,4096,1024) -> out=(186,-286,282) [int_err=0 LSB, trig_err=2/12 LSB, cyc=48]
PASS [Euler_Compound_Q2Q3]: in=(-256,256,-256) ang=(20000,-22000,12345) -> out=(13,435,51) [int_err=0 LSB, trig_err=5/12 LSB, cyc=48]
PASS [Euler_Oct_Apex_384]: in=(0,384,0) ang=(-6000,11000,-9000) -> out=(361,70,-105) [int_err=0 LSB, trig_err=2/16 LSB, cyc=48]
PASS [Euler_All_m32768]: in=(256,-256,128) ang=(-32768,-32768,-32768) -> out=(257,-256,130) [int_err=0 LSB, trig_err=2/12 LSB, cyc=48]
PASS: tb_cordic_rotator ALL TESTS PASSED.
tb/tb_cordic_rotator.v:355: $finish called at 17091000 (1ps)
```
*(Note: Every single test vector achieved **`int_err = 0 LSB`** bit-exact equivalence against the integer reference model and **`trig_err <= 7 LSBs`** against IEEE-754 floating-point trigonometry, well inside the `<= 12` / `<= 16` LSB contract limits).*

---

### 3.3 `tb_depth_projector` (`rtl/depth_projector.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_depth_projector -o .arkenos/sim/tb_depth_projector.vvp rtl/depth_projector.v tb/tb_depth_projector.v
/c/iverilog/bin/vvp .arkenos/sim/tb_depth_projector.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_depth_projector                          
==================================================
PASS [Center_Origin]: (0,0,0) -> (320,240) in 11 cycles
PASS [Unit_PP_z0]: (256,256,0) -> (448,112) in 11 cycles
PASS [Unit_NN_z0]: (-256,-256,0) -> (192,368) in 11 cycles
PASS [Unit_PN_z0]: (256,-256,0) -> (448,368) in 11 cycles
PASS [Unit_NP_z0]: (-256,256,0) -> (192,112) in 11 cycles
PASS [FarDepth_z1024_PP]: (256,256,1024) -> (384,176) in 11 cycles
PASS [FarDepth_z1024_NP]: (-512,512,1024) -> (192,112) in 11 cycles
PASS [NearClamp_z_m1024]: (64,64,-1024) -> (448,112) in 11 cycles
PASS [NearClamp_z_m2048]: (-128,-64,-2048) -> (64,368) in 11 cycles
PASS [SatClamp_MaxRightTop]: (512,512,-1024) -> (639,0) in 11 cycles
PASS [SatClamp_MaxLeftBot]: (-512,-512,-1024) -> (0,479) in 11 cycles
PASS [SatClamp_HugeCoords1]: (16384,-16384,0) -> (639,479) in 11 cycles
PASS [SatClamp_HugeCoords2]: (-16384,16384,0) -> (0,0) in 11 cycles
PASS [SatClamp_MinInt_m32768]: (-32768,-32768,0) -> (0,479) in 11 cycles
PASS: tb_depth_projector ALL TESTS PASSED.
tb/tb_depth_projector.v:139: $finish called at 3731000 (1ps)
```

---

### 3.4 `tb_line_rasterizer` (`rtl/line_rasterizer.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_line_rasterizer -o .arkenos/sim/tb_line_rasterizer.vvp rtl/line_rasterizer.v tb/tb_line_rasterizer.v
/c/iverilog/bin/vvp .arkenos/sim/tb_line_rasterizer.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_line_rasterizer (8 Octants & Backpressure)
==================================================
PASS [SinglePoint_Stall]: (320,240)->(320,240) emitted 1 pixels (stall_mode=1, cycles=1)
PASS [Horiz_LeftToRight]: (100,200)->(150,200) emitted 51 pixels (stall_mode=0, cycles=51)
PASS [Horiz_RightToLeft]: (150,200)->(100,200) emitted 51 pixels (stall_mode=1, cycles=151)
PASS [Vert_TopToBot]: (300,50)->(300,110) emitted 61 pixels (stall_mode=0, cycles=61)
PASS [Vert_BotToTop]: (300,110)->(300,50) emitted 61 pixels (stall_mode=1, cycles=181)
PASS [Diag45_SE]: (100,100)->(140,140) emitted 41 pixels (stall_mode=0, cycles=41)
PASS [Diag45_NW_Stall]: (140,140)->(100,100) emitted 41 pixels (stall_mode=2, cycles=79)
PASS [Octant0_Shallow_SE]: (50,50)->(110,75) emitted 61 pixels (stall_mode=2, cycles=120)
PASS [Octant1_Steep_SE]: (50,50)->(75,110) emitted 61 pixels (stall_mode=2, cycles=124)
PASS [Octant2_Steep_SW]: (200,50)->(175,110) emitted 61 pixels (stall_mode=2, cycles=116)
PASS [Octant3_Shallow_SW]: (200,50)->(140,75) emitted 61 pixels (stall_mode=2, cycles=115)
PASS [Octant4_Shallow_NW]: (200,200)->(140,175) emitted 61 pixels (stall_mode=2, cycles=132)
PASS [Octant5_Steep_NW]: (200,200)->(175,140) emitted 61 pixels (stall_mode=2, cycles=119)
PASS [Octant6_Steep_NE]: (50,200)->(75,140) emitted 61 pixels (stall_mode=2, cycles=117)
PASS [Octant7_Shallow_NE]: (50,200)->(110,175) emitted 61 pixels (stall_mode=2, cycles=129)
PASS [FullScreen_0_to_639]: (0,0)->(639,479) emitted 640 pixels (stall_mode=0, cycles=640)
PASS: tb_line_rasterizer ALL TESTS PASSED.
tb/tb_line_rasterizer.v:260: $finish called at 44591000 (1ps)
```

---

### 3.5 `tb_compute_core` (`rtl/compute_core.v` + `cordic_rotator.v` + `depth_projector.v` + `line_rasterizer.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_compute_core -o .arkenos/sim/tb_compute_core.vvp rtl/cordic_rotator.v rtl/depth_projector.v rtl/line_rasterizer.v rtl/compute_core.v tb/tb_compute_core.v
/c/iverilog/bin/vvp .arkenos/sim/tb_compute_core.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_compute_core (End-to-End 3D Edge Core)   
==================================================
PASS [Identity_Diag_NoStall]: (189,370)->(447,112) emitted 259 pixels with backpressure=0 in 373 cycles
PASS [Euler3D_CubeEdge_RandBackpressure]: (189,393)->(392,352) emitted 204 pixels with backpressure=1 in 521 cycles
PASS [RoofApex_Edge_RandBackpressure]: (280,90)->(385,47) emitted 106 pixels with backpressure=1 in 324 cycles
PASS [SinglePoint_Origin_RandBackpressure]: (320,240)->(320,240) emitted 1 pixels with backpressure=1 in 115 cycles
PASS: tb_compute_core ALL TESTS PASSED.
tb/tb_compute_core.v:389: $finish called at 26991000 (1ps)
```

---

### 3.6 `tb_vertex_rom` (`rtl/vertex_rom.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_vertex_rom -o .arkenos/sim/tb_vertex_rom.vvp rtl/vertex_rom.v tb/tb_vertex_rom.v
/c/iverilog/bin/vvp .arkenos/sim/tb_vertex_rom.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_vertex_rom (Model 0 & Model 1 Tables)    
==================================================
PASS [Test 1]: Model 0 (num_edges=16, edges 0..15 + OOB 16..31) verified.
PASS [Test 2]: Model 1 (num_edges=24, edges 0..23 + OOB 24..31) verified.
PASS: tb_vertex_rom ALL TESTS PASSED.
tb/tb_vertex_rom.v:193: $finish called at 1291000 (1ps)
```

---

### 3.7 `tb_core_dispatcher` (`rtl/core_dispatcher.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_core_dispatcher -o .arkenos/sim/tb_core_dispatcher.vvp rtl/core_dispatcher.v tb/tb_core_dispatcher.v
/c/iverilog/bin/vvp .arkenos/sim/tb_core_dispatcher.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_core_dispatcher (Clear, Angles, Dispatch)
==================================================
PASS [Test 1]: Reset initialization verified (angles = 2048, 4096, 1024).
PASS [Test 2]: Frame 1 clear sweep (0..76799), manual button angles (+512), and 16-edge dispatch verified.
PASS [Test 3]: Frame 2 (clear_en=0, auto_rotate=1, rot_btn=-512, 24 edges) verified.
PASS [Test 4]: Frame 3 (num_edges=0 -> 0 dispatches, rot_btn=6'b111111 algebraic cancellation) verified.
PASS: tb_core_dispatcher ALL TESTS PASSED.
tb/tb_core_dispatcher.v:308: $finish called at 1540531000 (1ps)
```

---

### 3.8 `tb_memory_arbiter` (`rtl/memory_arbiter.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_memory_arbiter -o .arkenos/sim/tb_memory_arbiter.vvp rtl/memory_arbiter.v tb/tb_memory_arbiter.v
/c/iverilog/bin/vvp .arkenos/sim/tb_memory_arbiter.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_memory_arbiter (4-Core & 8-Core Crossbar)
==================================================
PASS [Test 1]: 4-core conflict-free parallel writes to 4 distinct banks in 1 cycle verified.
PASS [Test 2]: 4-core same-bank collision round-robin fairness (2 grants/core over 8 cycles) verified.
PASS [Test 3]: 8-core same-bank collision round-robin fairness (2 grants/core over 16 cycles) verified.
PASS [Test 4]: 80/80 mixed-bank requests granted in 40 cycles with zero dropped grants.
PASS: tb_memory_arbiter ALL TESTS PASSED.
tb/tb_memory_arbiter.v:249: $finish called at 1400000 (1ps)
```

---

### 3.9 `tb_framebuffer_bram` (`rtl/framebuffer_bram.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_framebuffer_bram -o .arkenos/sim/tb_framebuffer_bram.vvp rtl/framebuffer_bram.v tb/tb_framebuffer_bram.v
/c/iverilog/bin/vvp .arkenos/sim/tb_framebuffer_bram.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_framebuffer_bram (4-Bank BRAM & Port-B)  
==================================================
PASS [Test 1]: 4-bank LSB interleaving {y[0],x[0]} and 1-cycle Port-B readback verified.
PASS [Test 2]: Shift-add addressing ((y>>1)*320 + (x>>1)) at all 4 viewport corners verified.
PASS [Test 3]: 4-bank parallel hardware clear verified.
PASS [Test 4]: Out-of-bounds Port-B read (vga_x=639, vga_y=500 -> 12'h000) verified.
PASS: tb_framebuffer_bram ALL TESTS PASSED.
tb/tb_framebuffer_bram.v:185: $finish called at 981000 (1ps)
```

---

### 3.10 `tb_vga_controller` (`rtl/vga_controller.v`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_vga_controller -o .arkenos/sim/tb_vga_controller.vvp rtl/vga_controller.v tb/tb_vga_controller.v
/c/iverilog/bin/vvp .arkenos/sim/tb_vga_controller.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_vga_controller (800x525 = 420,000 Cycles)
==================================================
PASS [Test 1]: Reset state verified (hsync=1, vsync=1, video_active=0, rgb=000).
PASS [Test 2]: Full 800x525=420,000 cycle sweep verified (active=307,200, hsync_low=50,400, vsync_low=1,600, frame_tick=1).
PASS [Test 3]: 1-cycle BRAM pipeline alignment and strict blanking RGB=000 verified.
PASS: tb_vga_controller ALL TESTS PASSED.
tb/tb_vga_controller.v:176: $finish called at 16800141000 (1ps)
```

---

### 3.11 `tb_top` (`rtl/top.v` — `NUM_CORES = 4` vs. `NUM_CORES = 8`)
**Command:**
```bash
/c/iverilog/bin/iverilog -g2012 -Wall -s tb_top -o .arkenos/sim/tb_top.vvp \
  rtl/clock_gen.v rtl/cordic_rotator.v rtl/depth_projector.v rtl/line_rasterizer.v \
  rtl/compute_core.v rtl/vertex_rom.v rtl/core_dispatcher.v rtl/memory_arbiter.v \
  rtl/framebuffer_bram.v rtl/vga_controller.v rtl/top.v tb/tb_top.v
/c/iverilog/bin/vvp .arkenos/sim/tb_top.vvp
```
**Output (`0` warnings):**
```text
==================================================
  TB: tb_top (4-Core vs 8-Core Full System Test)  
==================================================
PASS [Model0_CubePyramid Render]: cycles_4c=1554, cycles_8c=1144 (cycles_8c < cycles_4c verified).
PASS [Model0_CubePyramid Equivalence]: writes_4c=2984 == writes_8c=2984, 0/307,200 geometry mismatches (7 shared-vertex last-writer-wins pixels).
PASS [PPM Dump]: Wrote 640x480 frame to .arkenos/frame_model0_4core.ppm
PASS [PPM Dump]: Wrote 640x480 frame to .arkenos/frame_model0_8core.ppm
PASS [Model1_OctahedronCube Render]: cycles_4c=78725, cycles_8c=78082 (cycles_8c < cycles_4c verified).
PASS [Model1_OctahedronCube Equivalence]: writes_4c=3487 == writes_8c=3487, 0/307,200 geometry mismatches (2 shared-vertex last-writer-wins pixels).
PASS [PPM Dump]: Wrote 640x480 frame to .arkenos/frame_model1_8core.ppm
PASS: tb_top ALL SYSTEM TESTS & PPM DUMPS PASSED.
tb/tb_top.v:322: $finish called at 65753731000 (1ps)
```

---

## 4. Multi-Core Performance & Framebuffer Equivalence Summary (`NUM_CORES = 4` vs. `NUM_CORES = 8`)

| Geometry Model | Edges | Hardware Clear (`sw_clear_en`) | 4-Core Total Cycles (`cycles_4c`) | 8-Core Total Cycles (`cycles_8c`) | Compute-Only Cycles (`4c` vs. `8c`) | Compute Speedup | Non-Zero Pixels (`writes_4c` / `writes_8c`) | Wireframe Geometry Mismatches (`640x480`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Model 0: Cube + Roof Pyramid** | `16` | `0` (Disabled) | `1,554` | `1,144` | `1,554` vs. `1,144` | **`1.358x`** | `2,984` / `2,984` | **`0 / 307,200`** |
| **Model 1: Octahedron + Inner Cube** | `24` | `1` (`76,800` cyc) | `78,725` | `78,082` | `1,925` vs. `1,282` | **`1.502x`** | `3,487` / `3,487` | **`0 / 307,200`** |

---

## 5. Phase 3 & Phase 4 Formal Sign-Off

> **Phase 3 & Phase 4 Verification Sign-Off:**  
> All 10 unit testbenches and the top-level 4-core/8-core comparison testbench (`tb_top`), including the Phase 4 corner-case expansions (`LOW-1` `-16'sd32768` coordinate saturation in `tb_depth_projector`, `LOW-2` `num_edges=0` and `rot_btn=6'b111111` cancellation in `tb_core_dispatcher`, and `LOW-3` out-of-bounds Port-B read clamping in `tb_framebuffer_bram`), compile with **zero warnings** under `iverilog -g2012 -Wall` and pass **100% of self-checking assertions (`90/90` PASS, `0` FAIL)** against `rtl/*.v`. Both `NUM_CORES = 4` and `NUM_CORES = 8` produce identical `640x480` wireframe geometry (`2,984` pixels on Model 0; `3,487` pixels on Model 1), `cycles_8c < cycles_4c` is confirmed on both models, and all rendered PNG artifacts (`render_model0_4core.png`, `render_model0_8core.png`, `render_model1_8core.png`) have been exported and visually inspected in `.arkenos/artifacts/`.  
>  
> **Signed:** *Blackout (`blackout`), Reliability & Verification Engineer*  
> **Date:** *2026-11-05*
