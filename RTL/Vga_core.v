module Vga_core (
    // the write clk of vga core is final output of clk divider also used as read clk from frame_buffer
    input wire wr_clk,
    input wire reset,
    
    // Pixel inputs from 4 Frame Buffer Banks
    input wire [3:0] fb_data_0,
    input wire [3:0] fb_data_1,
    input wire [3:0] fb_data_2,
    input wire [3:0] fb_data_3,
    
    // Address sent to ALL 4 FB banks simultaneously
    output wire [16:0] read_addr,
    
    // Physical VGA Signals
    output reg hsync,
    output reg vsync,
    output reg  [7:0]  vga_luminance   // 8-bit monochrome intensity (0x00 = Black, 0xFF = White)
);

wire vcount_max, hcout_max;
reg [9:0] vcount;
reg [9:0] hcount;
reg active_video_q;
reg [1:0] bank_select;
// to be pushed out as hsync and vsync signals next cycle
reg hsync_q;
reg vsync_q;

wire [6:0] v_bank = vcount[8:2];
// 512 + 128 factored w vbank
assign read_addr = (v_bank << 9) + (v_bank << 7) + hcount;

always@(posedge wr_clk)begin
    if (reset)begin
        hcount <= 10'd0;
            vcount <= 10'd0;
            hsync_q <= 1'b1;
            vsync_q <= 1'b1;
            active_video_q <= 1'b0;
            bank_select <= 2'b00;
            hsync <= 1'b1;
            vsync <= 1'b1;
            vga_luminance <= 8'b0;
    end else begin
        if (hcount == 10'd799) begin
            hcount <= 10'd0;
            if (vcount == 10'd524) begin
                vcount <= 10'd0;
            end else begin
                vcount <= vcount + 1'b1;
            end
        end else begin
            hcount <= hcount + 1'b1;
        end
// sync bit , showing sync not needed incase it is in blank space. only active region tracked
        hsync_q <= ~(hcount >= 10'd656 && hcount < 10'd752);
        vsync_q <= ~(vcount >= 10'd490 && vcount < 10'd492);
        active_video_q <= (hcount < 10'd640) && (vcount < 10'd480);
        bank_select <= vcount[1:0];

        hsync <= hsync_q;
        vsync <= vsync_q;

        if (active_video_q) begin
            case (bank_select)
            //4 bit quanized shaders converterted to required 8 bit values vga standard
                2'b00: vga_luminance <= fb_data_0<<4;
                2'b01: vga_luminance <= fb_data_1<<4;
                2'b10: vga_luminance <= fb_data_2<<4;
                2'b11: vga_luminance <= fb_data_3<<4;
            endcase
        end else begin
            vga_luminance <= 8'd0;
        end
    end
end

endmodule