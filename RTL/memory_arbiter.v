`timescale 1ns / 1ps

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

    wire [NUM_CORES*2-1:0]  cbank_bus;
    wire [NUM_CORES*17-1:0] caddr_bus;

    genvar c;
    generate
        for (c = 0; c < NUM_CORES; c = c + 1) begin : gen_addr
            wire [9:0] px     = core_pixel_x[c*10 +: 10];
            wire [8:0] py     = core_pixel_y[c*9 +: 9];
            wire [8:0] half_x = px[9:1];
            wire [7:0] half_y = py[8:1];

            assign cbank_bus[c*2 +: 2]   = {py[0], px[0]};
            assign caddr_bus[c*17 +: 17] = {1'b0, half_y, 8'd0} + {3'b0, half_y, 6'd0} + {8'd0, half_x};
        end
    endgenerate

    reg [15:0] rr_ptr_bus;
    reg [15:0] next_rr_ptr_bus;

    integer b, offset, cand, win_c;
    reg     found;

    always @(*) begin
        core_grant      = {NUM_CORES{1'b0}};
        bank_we         = 4'b0000;
        bank_waddr      = {(4*17){1'b0}};
        bank_wdata      = {(4*COLOR_W){1'b0}};
        next_rr_ptr_bus = rr_ptr_bus;

        for (b = 0; b < 4; b = b + 1) begin
            found = 1'b0;
            win_c = 0;
            for (offset = 0; offset < NUM_CORES; offset = offset + 1) begin
                cand = rr_ptr_bus[b*4 +: 4] + offset;
                if (cand >= NUM_CORES)
                    cand = cand - NUM_CORES;
                if (!found && core_req[cand] && (cbank_bus[cand*2 +: 2] == b[1:0])) begin
                    found = 1'b1;
                    win_c = cand;
                end
            end

            if (found) begin
                core_grant[win_c]                  = 1'b1;
                bank_we[b]                         = 1'b1;
                bank_waddr[b*17 +: 17]             = caddr_bus[win_c*17 +: 17];
                bank_wdata[b*COLOR_W +: COLOR_W]   = core_pixel_color[win_c*COLOR_W +: COLOR_W];
                if (win_c + 1 >= NUM_CORES)
                    next_rr_ptr_bus[b*4 +: 4] = 4'd0;
                else
                    next_rr_ptr_bus[b*4 +: 4] = win_c[3:0] + 4'd1;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rr_ptr_bus <= 16'd0;
        end else begin
            rr_ptr_bus <= next_rr_ptr_bus;
        end
    end

endmodule
