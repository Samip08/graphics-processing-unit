################################################################################
# Generic FPGA Pin & Timing Constraints Template (XDC Format)
# Target Top Module: top (rtl/top.v)
# Note: Replace <PIN_...> placeholders with board-specific package pins
#       (e.g., Digilent Basys 3 / Nexys A7 / Arty A7) before synthesis/bitstream.
################################################################################

## 1. System Clock Input (50 MHz nominal system clock -> 25 MHz VGA pixel clock)
set_property -dict { PACKAGE_PIN <PIN_CLK>          IOSTANDARD LVCMOS33 } [get_ports { clk }];
create_clock -add -name sys_clk_pin -period 20.00 -waveform {0 10} [get_ports { clk }];

## Generated 25 MHz VGA Clock & Cross-Domain Timing Exception
create_generated_clock -name vga_clk -source [get_ports { clk }] -divide_by 2 [get_pins { u_clock_gen/clk_vga_reg/Q }];
set_false_path -from [get_clocks vga_clk] -to [get_clocks sys_clk_pin]
set_false_path -from [get_clocks sys_clk_pin] -to [get_clocks vga_clk]

## 2. Active-Low Asynchronous Reset
set_property -dict { PACKAGE_PIN <PIN_RST_N>        IOSTANDARD LVCMOS33 } [get_ports { rst_n }];

## 3. Manual Euler Rotation Pushbuttons (btn_rot[5:0]) & Render Trigger (btn_render)
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_XP>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[0] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_XN>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[1] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_YP>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[2] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_YN>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[3] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_ZP>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[4] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_ROT_ZN>   IOSTANDARD LVCMOS33 } [get_ports { btn_rot[5] }];
set_property -dict { PACKAGE_PIN <PIN_BTN_RENDER>   IOSTANDARD LVCMOS33 } [get_ports { btn_render }];

## 4. Mode Slide Switches
set_property -dict { PACKAGE_PIN <PIN_SW_AUTO_ROT>  IOSTANDARD LVCMOS33 } [get_ports { sw_auto_rot }];
set_property -dict { PACKAGE_PIN <PIN_SW_MODEL_SEL> IOSTANDARD LVCMOS33 } [get_ports { sw_model_sel }];
set_property -dict { PACKAGE_PIN <PIN_SW_CLEAR_EN>  IOSTANDARD LVCMOS33 } [get_ports { sw_clear_en }];

## 5. 12-Bit RGB444 VGA Video Output & Sync Signals
set_property -dict { PACKAGE_PIN <PIN_VGA_R0>       IOSTANDARD LVCMOS33 } [get_ports { vga_r[0] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_R1>       IOSTANDARD LVCMOS33 } [get_ports { vga_r[1] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_R2>       IOSTANDARD LVCMOS33 } [get_ports { vga_r[2] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_R3>       IOSTANDARD LVCMOS33 } [get_ports { vga_r[3] }];

set_property -dict { PACKAGE_PIN <PIN_VGA_G0>       IOSTANDARD LVCMOS33 } [get_ports { vga_g[0] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_G1>       IOSTANDARD LVCMOS33 } [get_ports { vga_g[1] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_G2>       IOSTANDARD LVCMOS33 } [get_ports { vga_g[2] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_G3>       IOSTANDARD LVCMOS33 } [get_ports { vga_g[3] }];

set_property -dict { PACKAGE_PIN <PIN_VGA_B0>       IOSTANDARD LVCMOS33 } [get_ports { vga_b[0] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_B1>       IOSTANDARD LVCMOS33 } [get_ports { vga_b[1] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_B2>       IOSTANDARD LVCMOS33 } [get_ports { vga_b[2] }];
set_property -dict { PACKAGE_PIN <PIN_VGA_B3>       IOSTANDARD LVCMOS33 } [get_ports { vga_b[3] }];

set_property -dict { PACKAGE_PIN <PIN_VGA_HSYNC>    IOSTANDARD LVCMOS33 } [get_ports { vga_hsync }];
set_property -dict { PACKAGE_PIN <PIN_VGA_VSYNC>    IOSTANDARD LVCMOS33 } [get_ports { vga_vsync }];
set_property -dict { PACKAGE_PIN <PIN_VGA_ACTIVE>   IOSTANDARD LVCMOS33 } [get_ports { vga_video_active }];

## 6. Status & Core Activity LEDs (4-Core Default; uncomment 4..7 for NUM_CORES=8)
set_property -dict { PACKAGE_PIN <PIN_LED_BUSY>     IOSTANDARD LVCMOS33 } [get_ports { frame_busy }];
set_property -dict { PACKAGE_PIN <PIN_LED_DONE>     IOSTANDARD LVCMOS33 } [get_ports { frame_done }];
set_property -dict { PACKAGE_PIN <PIN_LED_CORE0>    IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[0] }];
set_property -dict { PACKAGE_PIN <PIN_LED_CORE1>    IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[1] }];
set_property -dict { PACKAGE_PIN <PIN_LED_CORE2>    IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[2] }];
set_property -dict { PACKAGE_PIN <PIN_LED_CORE3>    IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[3] }];
# set_property -dict { PACKAGE_PIN <PIN_LED_CORE4>  IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[4] }];
# set_property -dict { PACKAGE_PIN <PIN_LED_CORE5>  IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[5] }];
# set_property -dict { PACKAGE_PIN <PIN_LED_CORE6>  IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[6] }];
# set_property -dict { PACKAGE_PIN <PIN_LED_CORE7>  IOSTANDARD LVCMOS33 } [get_ports { cores_active_led[7] }];
