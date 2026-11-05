`timescale 1ns / 1ps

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

    assign num_edges = (model_sel == 1'b0) ? 5'd16 : 5'd24;

    localparam signed [15:0] P10 =  16'sd256;
    localparam signed [15:0] M10 = -16'sd256;
    localparam signed [15:0] P15 =  16'sd384;
    localparam signed [15:0] M15 = -16'sd384;
    localparam signed [15:0] P05 =  16'sd128;
    localparam signed [15:0] M05 = -16'sd128;
    localparam signed [15:0] Z0  =  16'sd0;

    initial begin
        v0_x       = 16'sd0;
        v0_y       = 16'sd0;
        v0_z       = 16'sd0;
        v1_x       = 16'sd0;
        v1_y       = 16'sd0;
        v1_z       = 16'sd0;
        edge_color = {COLOR_W{1'b0}};
    end

    always @(posedge clk) begin
        if (model_sel == 1'b0) begin
            case (edge_idx)
                5'd0:  begin v0_x <= M10; v0_y <= M10; v0_z <= M10; v1_x <= P10; v1_y <= M10; v1_z <= M10; edge_color <= 12'h0FF; end
                5'd1:  begin v0_x <= P10; v0_y <= M10; v0_z <= M10; v1_x <= P10; v1_y <= P10; v1_z <= M10; edge_color <= 12'h0FF; end
                5'd2:  begin v0_x <= P10; v0_y <= P10; v0_z <= M10; v1_x <= M10; v1_y <= P10; v1_z <= M10; edge_color <= 12'h0FF; end
                5'd3:  begin v0_x <= M10; v0_y <= P10; v0_z <= M10; v1_x <= M10; v1_y <= M10; v1_z <= M10; edge_color <= 12'h0FF; end
                5'd4:  begin v0_x <= M10; v0_y <= M10; v0_z <= P10; v1_x <= P10; v1_y <= M10; v1_z <= P10; edge_color <= 12'hF0F; end
                5'd5:  begin v0_x <= P10; v0_y <= M10; v0_z <= P10; v1_x <= P10; v1_y <= P10; v1_z <= P10; edge_color <= 12'hF0F; end
                5'd6:  begin v0_x <= P10; v0_y <= P10; v0_z <= P10; v1_x <= M10; v1_y <= P10; v1_z <= P10; edge_color <= 12'hF0F; end
                5'd7:  begin v0_x <= M10; v0_y <= P10; v0_z <= P10; v1_x <= M10; v1_y <= M10; v1_z <= P10; edge_color <= 12'hF0F; end
                5'd8:  begin v0_x <= M10; v0_y <= M10; v0_z <= M10; v1_x <= M10; v1_y <= M10; v1_z <= P10; edge_color <= 12'hFF0; end
                5'd9:  begin v0_x <= P10; v0_y <= M10; v0_z <= M10; v1_x <= P10; v1_y <= M10; v1_z <= P10; edge_color <= 12'hFF0; end
                5'd10: begin v0_x <= P10; v0_y <= P10; v0_z <= M10; v1_x <= P10; v1_y <= P10; v1_z <= P10; edge_color <= 12'hFF0; end
                5'd11: begin v0_x <= M10; v0_y <= P10; v0_z <= M10; v1_x <= M10; v1_y <= P10; v1_z <= P10; edge_color <= 12'hFF0; end
                5'd12: begin v0_x <= M10; v0_y <= P10; v0_z <= M10; v1_x <= Z0;  v1_y <= P15; v1_z <= Z0;  edge_color <= 12'h0F0; end
                5'd13: begin v0_x <= P10; v0_y <= P10; v0_z <= M10; v1_x <= Z0;  v1_y <= P15; v1_z <= Z0;  edge_color <= 12'h0F0; end
                5'd14: begin v0_x <= P10; v0_y <= P10; v0_z <= P10; v1_x <= Z0;  v1_y <= P15; v1_z <= Z0;  edge_color <= 12'h0F0; end
                5'd15: begin v0_x <= M10; v0_y <= P10; v0_z <= P10; v1_x <= Z0;  v1_y <= P15; v1_z <= Z0;  edge_color <= 12'h0F0; end
                default: begin
                    v0_x <= Z0; v0_y <= Z0; v0_z <= Z0;
                    v1_x <= Z0; v1_y <= Z0; v1_z <= Z0;
                    edge_color <= 12'h000;
                end
            endcase
        end else begin
            case (edge_idx)
                5'd0:  begin v0_x <= Z0;  v0_y <= P15; v0_z <= Z0;  v1_x <= P15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'hF80; end
                5'd1:  begin v0_x <= Z0;  v0_y <= P15; v0_z <= Z0;  v1_x <= M15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'hF80; end
                5'd2:  begin v0_x <= Z0;  v0_y <= P15; v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= P15; edge_color <= 12'hF80; end
                5'd3:  begin v0_x <= Z0;  v0_y <= P15; v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= M15; edge_color <= 12'hF80; end
                5'd4:  begin v0_x <= Z0;  v0_y <= M15; v0_z <= Z0;  v1_x <= P15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'hF08; end
                5'd5:  begin v0_x <= Z0;  v0_y <= M15; v0_z <= Z0;  v1_x <= M15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'hF08; end
                5'd6:  begin v0_x <= Z0;  v0_y <= M15; v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= P15; edge_color <= 12'hF08; end
                5'd7:  begin v0_x <= Z0;  v0_y <= M15; v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= M15; edge_color <= 12'hF08; end
                5'd8:  begin v0_x <= P15; v0_y <= Z0;  v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= P15; edge_color <= 12'h0F8; end
                5'd9:  begin v0_x <= Z0;  v0_y <= Z0;  v0_z <= P15; v1_x <= M15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'h0F8; end
                5'd10: begin v0_x <= M15; v0_y <= Z0;  v0_z <= Z0;  v1_x <= Z0;  v1_y <= Z0;  v1_z <= M15; edge_color <= 12'h0F8; end
                5'd11: begin v0_x <= Z0;  v0_y <= Z0;  v0_z <= M15; v1_x <= P15; v1_y <= Z0;  v1_z <= Z0;  edge_color <= 12'h0F8; end
                5'd12: begin v0_x <= M05; v0_y <= M05; v0_z <= M05; v1_x <= P05; v1_y <= M05; v1_z <= M05; edge_color <= 12'hFFF; end
                5'd13: begin v0_x <= P05; v0_y <= M05; v0_z <= M05; v1_x <= P05; v1_y <= P05; v1_z <= M05; edge_color <= 12'hFFF; end
                5'd14: begin v0_x <= P05; v0_y <= P05; v0_z <= M05; v1_x <= M05; v1_y <= P05; v1_z <= M05; edge_color <= 12'hFFF; end
                5'd15: begin v0_x <= M05; v0_y <= P05; v0_z <= M05; v1_x <= M05; v1_y <= M05; v1_z <= M05; edge_color <= 12'hFFF; end
                5'd16: begin v0_x <= M05; v0_y <= M05; v0_z <= P05; v1_x <= P05; v1_y <= M05; v1_z <= P05; edge_color <= 12'h8CF; end
                5'd17: begin v0_x <= P05; v0_y <= M05; v0_z <= P05; v1_x <= P05; v1_y <= P05; v1_z <= P05; edge_color <= 12'h8CF; end
                5'd18: begin v0_x <= P05; v0_y <= P05; v0_z <= P05; v1_x <= M05; v1_y <= P05; v1_z <= P05; edge_color <= 12'h8CF; end
                5'd19: begin v0_x <= M05; v0_y <= P05; v0_z <= P05; v1_x <= M05; v1_y <= M05; v1_z <= P05; edge_color <= 12'h8CF; end
                5'd20: begin v0_x <= M05; v0_y <= M05; v0_z <= M05; v1_x <= M05; v1_y <= M05; v1_z <= P05; edge_color <= 12'hFF8; end
                5'd21: begin v0_x <= P05; v0_y <= M05; v0_z <= M05; v1_x <= P05; v1_y <= M05; v1_z <= P05; edge_color <= 12'hFF8; end
                5'd22: begin v0_x <= P05; v0_y <= P05; v0_z <= M05; v1_x <= P05; v1_y <= P05; v1_z <= P05; edge_color <= 12'hFF8; end
                5'd23: begin v0_x <= M05; v0_y <= P05; v0_z <= M05; v1_x <= M05; v1_y <= P05; v1_z <= P05; edge_color <= 12'hFF8; end
                default: begin
                    v0_x <= Z0; v0_y <= Z0; v0_z <= Z0;
                    v1_x <= Z0; v1_y <= Z0; v1_z <= Z0;
                    edge_color <= 12'h000;
                end
            endcase
        end
    end

endmodule
