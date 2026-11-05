`timescale 1ns / 1ps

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

    localparam [9:0] H_ACTIVE = 10'd640;
    localparam [9:0] H_FP     = 10'd16;
    localparam [9:0] H_SYNC   = 10'd96;
    localparam [9:0] H_BP     = 10'd48;
    localparam [9:0] H_TOTAL  = H_ACTIVE + H_FP + H_SYNC + H_BP; // 800

    localparam [9:0] V_ACTIVE = 10'd480;
    localparam [9:0] V_FP     = 10'd10;
    localparam [9:0] V_SYNC   = 10'd2;
    localparam [9:0] V_BP     = 10'd33;
    localparam [9:0] V_TOTAL  = V_ACTIVE + V_FP + V_SYNC + V_BP; // 525

    reg [9:0] h_cnt;
    reg [9:0] v_cnt;

    wire active_now = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);
    wire hsync_now  = ~((h_cnt >= (H_ACTIVE + H_FP)) && (h_cnt < (H_ACTIVE + H_FP + H_SYNC)));
    wire vsync_now  = ~((v_cnt >= (V_ACTIVE + V_FP)) && (v_cnt < (V_ACTIVE + V_FP + V_SYNC)));

    assign fb_read_x = (h_cnt < H_ACTIVE) ? h_cnt : 10'd0;
    assign fb_read_y = (v_cnt < V_ACTIVE) ? v_cnt[8:0] : 9'd0;

    always @(posedge clk_vga or negedge rst_n) begin
        if (!rst_n) begin
            h_cnt        <= 10'd0;
            v_cnt        <= 10'd0;
            vga_hsync    <= 1'b1;
            vga_vsync    <= 1'b1;
            video_active <= 1'b0;
            frame_tick   <= 1'b0;
        end else begin
            if (h_cnt == H_TOTAL - 10'd1) begin
                h_cnt <= 10'd0;
                if (v_cnt == V_TOTAL - 10'd1)
                    v_cnt <= 10'd0;
                else
                    v_cnt <= v_cnt + 10'd1;
            end else begin
                h_cnt <= h_cnt + 10'd1;
            end

            vga_hsync    <= hsync_now;
            vga_vsync    <= vsync_now;
            video_active <= active_now;
            frame_tick   <= (h_cnt == 10'd0) && (v_cnt == V_ACTIVE);
        end
    end

    always @(*) begin
        if (video_active) begin
            vga_r = fb_pixel_in[11:8];
            vga_g = fb_pixel_in[7:4];
            vga_b = fb_pixel_in[3:0];
        end else begin
            vga_r = 4'h0;
            vga_g = 4'h0;
            vga_b = 4'h0;
        end
    end

endmodule
