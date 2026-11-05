`timescale 1ns / 1ps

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

    (* ram_style = "block" *) reg [COLOR_W-1:0] mem0 [0:BANK_DEPTH-1];
    (* ram_style = "block" *) reg [COLOR_W-1:0] mem1 [0:BANK_DEPTH-1];
    (* ram_style = "block" *) reg [COLOR_W-1:0] mem2 [0:BANK_DEPTH-1];
    (* ram_style = "block" *) reg [COLOR_W-1:0] mem3 [0:BANK_DEPTH-1];

    reg [COLOR_W-1:0] dout0, dout1, dout2, dout3;
    reg [1:0]         vga_bank_sel_d1;

    integer init_idx;
    initial begin
        dout0           = {COLOR_W{1'b0}};
        dout1           = {COLOR_W{1'b0}};
        dout2           = {COLOR_W{1'b0}};
        dout3           = {COLOR_W{1'b0}};
        vga_bank_sel_d1 = 2'b00;
        for (init_idx = 0; init_idx < BANK_DEPTH; init_idx = init_idx + 1) begin
            mem0[init_idx] = {COLOR_W{1'b0}};
            mem1[init_idx] = {COLOR_W{1'b0}};
            mem2[init_idx] = {COLOR_W{1'b0}};
            mem3[init_idx] = {COLOR_W{1'b0}};
        end
    end

    wire [16:0] waddr0 = clear_we ? clear_addr : bank_waddr[0*17 +: 17];
    wire [16:0] waddr1 = clear_we ? clear_addr : bank_waddr[1*17 +: 17];
    wire [16:0] waddr2 = clear_we ? clear_addr : bank_waddr[2*17 +: 17];
    wire [16:0] waddr3 = clear_we ? clear_addr : bank_waddr[3*17 +: 17];

    wire [COLOR_W-1:0] wdata0 = clear_we ? {COLOR_W{1'b0}} : bank_wdata[0*COLOR_W +: COLOR_W];
    wire [COLOR_W-1:0] wdata1 = clear_we ? {COLOR_W{1'b0}} : bank_wdata[1*COLOR_W +: COLOR_W];
    wire [COLOR_W-1:0] wdata2 = clear_we ? {COLOR_W{1'b0}} : bank_wdata[2*COLOR_W +: COLOR_W];
    wire [COLOR_W-1:0] wdata3 = clear_we ? {COLOR_W{1'b0}} : bank_wdata[3*COLOR_W +: COLOR_W];

    wire we0 = clear_we | bank_we[0];
    wire we1 = clear_we | bank_we[1];
    wire we2 = clear_we | bank_we[2];
    wire we3 = clear_we | bank_we[3];

    always @(posedge clk_sys) begin
        if (we0 && (waddr0 < BANK_DEPTH[16:0]))
            mem0[waddr0] <= wdata0;
        if (we1 && (waddr1 < BANK_DEPTH[16:0]))
            mem1[waddr1] <= wdata1;
        if (we2 && (waddr2 < BANK_DEPTH[16:0]))
            mem2[waddr2] <= wdata2;
        if (we3 && (waddr3 < BANK_DEPTH[16:0]))
            mem3[waddr3] <= wdata3;
    end

    wire [8:0]  vga_half_x    = vga_x[9:1];
    wire [7:0]  vga_half_y    = vga_y[8:1];
    wire [1:0]  vga_bank_sel  = {vga_y[0], vga_x[0]};
    wire [16:0] vga_bank_addr = {1'b0, vga_half_y, 8'd0} + {3'b0, vga_half_y, 6'd0} + {8'd0, vga_half_x};

    always @(posedge clk_vga) begin
        vga_bank_sel_d1 <= vga_bank_sel;
        if (vga_bank_addr < BANK_DEPTH[16:0]) begin
            dout0 <= mem0[vga_bank_addr];
            dout1 <= mem1[vga_bank_addr];
            dout2 <= mem2[vga_bank_addr];
            dout3 <= mem3[vga_bank_addr];
        end else begin
            dout0 <= {COLOR_W{1'b0}};
            dout1 <= {COLOR_W{1'b0}};
            dout2 <= {COLOR_W{1'b0}};
            dout3 <= {COLOR_W{1'b0}};
        end
    end

    always @(*) begin
        case (vga_bank_sel_d1)
            2'b00:   vga_pixel_data = dout0;
            2'b01:   vga_pixel_data = dout1;
            2'b10:   vga_pixel_data = dout2;
            2'b11:   vga_pixel_data = dout3;
            default: vga_pixel_data = {COLOR_W{1'b0}};
        endcase
    end

endmodule
