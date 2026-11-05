`timescale 1ns / 1ps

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

    wire clk_vga;
    wire pix_stb;
    wire vsync_rising_sys;

    clock_gen #(
        .DIV_FACTOR(CLK_DIV)
    ) u_clock_gen (
        .clk_sys          (clk),
        .rst_n            (rst_n),
        .vga_vsync_async  (vga_vsync),
        .clk_vga          (clk_vga),
        .pix_stb          (pix_stb),
        .vsync_rising_sys (vsync_rising_sys)
    );

    wire [4:0]               rom_edge_idx;
    wire [4:0]               num_edges;
    wire signed [15:0]       rom_v0_x, rom_v0_y, rom_v0_z;
    wire signed [15:0]       rom_v1_x, rom_v1_y, rom_v1_z;
    wire [COLOR_W-1:0]       rom_edge_color;

    vertex_rom #(
        .COLOR_W(COLOR_W)
    ) u_vertex_rom (
        .clk        (clk),
        .model_sel  (sw_model_sel),
        .edge_idx   (rom_edge_idx),
        .num_edges  (num_edges),
        .v0_x       (rom_v0_x),
        .v0_y       (rom_v0_y),
        .v0_z       (rom_v0_z),
        .v1_x       (rom_v1_x),
        .v1_y       (rom_v1_y),
        .v1_z       (rom_v1_z),
        .edge_color (rom_edge_color)
    );

    wire                         fb_clear_we;
    wire [16:0]                  fb_clear_addr;
    wire [NUM_CORES-1:0]         core_busy;
    wire [NUM_CORES-1:0]         core_start;
    wire [NUM_CORES-1:0]         core_done;
    wire signed [15:0]           dispatch_v0_x, dispatch_v0_y, dispatch_v0_z;
    wire signed [15:0]           dispatch_v1_x, dispatch_v1_y, dispatch_v1_z;
    wire [COLOR_W-1:0]           dispatch_color;
    wire signed [15:0]           angle_x, angle_y, angle_z;

    wire render_trig_comb = btn_render | (sw_auto_rot & vsync_rising_sys);

    core_dispatcher #(
        .NUM_CORES  (NUM_CORES),
        .COLOR_W    (COLOR_W),
        .BANK_DEPTH (BANK_DEPTH)
    ) u_core_dispatcher (
        .clk            (clk),
        .rst_n          (rst_n),
        .render_trigger (render_trig_comb),
        .auto_rotate    (sw_auto_rot),
        .rot_btn        (btn_rot),
        .init_angle_x   (INIT_ANGLE_X),
        .init_angle_y   (INIT_ANGLE_Y),
        .init_angle_z   (INIT_ANGLE_Z),
        .clear_en       (sw_clear_en),
        .num_edges      (num_edges),
        .rom_edge_idx   (rom_edge_idx),
        .rom_v0_x       (rom_v0_x),
        .rom_v0_y       (rom_v0_y),
        .rom_v0_z       (rom_v0_z),
        .rom_v1_x       (rom_v1_x),
        .rom_v1_y       (rom_v1_y),
        .rom_v1_z       (rom_v1_z),
        .rom_edge_color (rom_edge_color),
        .fb_clear_we    (fb_clear_we),
        .fb_clear_addr  (fb_clear_addr),
        .core_busy      (core_busy),
        .core_start     (core_start),
        .dispatch_v0_x  (dispatch_v0_x),
        .dispatch_v0_y  (dispatch_v0_y),
        .dispatch_v0_z  (dispatch_v0_z),
        .dispatch_v1_x  (dispatch_v1_x),
        .dispatch_v1_y  (dispatch_v1_y),
        .dispatch_v1_z  (dispatch_v1_z),
        .dispatch_color (dispatch_color),
        .angle_x        (angle_x),
        .angle_y        (angle_y),
        .angle_z        (angle_z),
        .frame_busy     (frame_busy),
        .frame_done     (frame_done)
    );

    wire [NUM_CORES-1:0]         arb_req;
    wire [NUM_CORES-1:0]         arb_grant;
    wire [NUM_CORES*10-1:0]      core_pixel_x;
    wire [NUM_CORES*9-1:0]       core_pixel_y;
    wire [NUM_CORES*COLOR_W-1:0] core_pixel_color;

    genvar gi;
    generate
        for (gi = 0; gi < NUM_CORES; gi = gi + 1) begin : gen_cores
            compute_core #(
                .COLOR_W       (COLOR_W),
                .CORDIC_STAGES (CORDIC_STAGES),
                .SCREEN_W      (640),
                .SCREEN_H      (480)
            ) u_compute_core (
                .clk         (clk),
                .rst_n       (rst_n),
                .start       (core_start[gi]),
                .v0_x        (dispatch_v0_x),
                .v0_y        (dispatch_v0_y),
                .v0_z        (dispatch_v0_z),
                .v1_x        (dispatch_v1_x),
                .v1_y        (dispatch_v1_y),
                .v1_z        (dispatch_v1_z),
                .edge_color  (dispatch_color),
                .angle_x     (angle_x),
                .angle_y     (angle_y),
                .angle_z     (angle_z),
                .arb_grant   (arb_grant[gi]),
                .arb_req     (arb_req[gi]),
                .pixel_x     (core_pixel_x[gi*10 +: 10]),
                .pixel_y     (core_pixel_y[gi*9 +: 9]),
                .pixel_color (core_pixel_color[gi*COLOR_W +: COLOR_W]),
                .busy        (core_busy[gi]),
                .done        (core_done[gi])
            );
        end
    endgenerate

    wire [3:0]           bank_we;
    wire [4*17-1:0]      bank_waddr;
    wire [4*COLOR_W-1:0] bank_wdata;

    memory_arbiter #(
        .NUM_CORES (NUM_CORES),
        .COLOR_W   (COLOR_W)
    ) u_memory_arbiter (
        .clk              (clk),
        .rst_n            (rst_n),
        .core_req         (arb_req),
        .core_pixel_x     (core_pixel_x),
        .core_pixel_y     (core_pixel_y),
        .core_pixel_color (core_pixel_color),
        .core_grant       (arb_grant),
        .bank_we          (bank_we),
        .bank_waddr       (bank_waddr),
        .bank_wdata       (bank_wdata)
    );

    wire [9:0]         vga_read_x;
    wire [8:0]         vga_read_y;
    wire [COLOR_W-1:0] vga_pixel_data;
    wire               vga_frame_tick;

    framebuffer_bram #(
        .COLOR_W    (COLOR_W),
        .BANK_DEPTH (BANK_DEPTH)
    ) u_framebuffer_bram (
        .clk_sys        (clk),
        .clk_vga        (clk_vga),
        .clear_we       (fb_clear_we),
        .clear_addr     (fb_clear_addr),
        .bank_we        (bank_we),
        .bank_waddr     (bank_waddr),
        .bank_wdata     (bank_wdata),
        .vga_x          (vga_read_x),
        .vga_y          (vga_read_y),
        .vga_pixel_data (vga_pixel_data)
    );

    vga_controller u_vga_controller (
        .clk_vga      (clk_vga),
        .rst_n        (rst_n),
        .fb_read_x    (vga_read_x),
        .fb_read_y    (vga_read_y),
        .fb_pixel_in  (vga_pixel_data),
        .vga_hsync    (vga_hsync),
        .vga_vsync    (vga_vsync),
        .vga_r        (vga_r),
        .vga_g        (vga_g),
        .vga_b        (vga_b),
        .video_active (vga_video_active),
        .frame_tick   (vga_frame_tick)
    );

    assign cores_active_led = core_busy;

endmodule
