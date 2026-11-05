`timescale 1ns / 1ps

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

    localparam [1:0] ST_IDLE  = 2'd0,
                     ST_DIV   = 2'd1,
                     ST_CLAMP = 2'd2;

    reg [1:0]  state;
    reg [3:0]  bit_idx;
    reg        sign_x, sign_y;
    reg [16:0] z_eff_reg;
    reg [27:0] rem_x, rem_y;
    reg [9:0]  quot_x, quot_y;

    wire signed [17:0] z_sum     = $signed({{2{CAM_DIST_Q[15]}}, CAM_DIST_Q}) + $signed({{2{z_in[15]}}, z_in});
    wire signed [17:0] min_z_ext = $signed({{2{MIN_Z_Q[15]}}, MIN_Z_Q});
    wire [16:0]        z_eff_in  = (z_sum < min_z_ext) ? {1'b0, MIN_Z_Q[15:0]} : z_sum[16:0];

    wire signed [16:0] x_ext = {x_in[15], x_in};
    wire signed [16:0] y_ext = {y_in[15], y_in};
    wire [16:0]        abs_x = (x_ext < 17'sd0) ? (-x_ext) : x_ext;
    wire [16:0]        abs_y = (y_ext < 17'sd0) ? (-y_ext) : y_ext;

    wire [27:0] shifted_z = ({11'd0, z_eff_reg} << bit_idx);

    wire signed [12:0] sx_raw = sign_x ? ($signed(CENTER_X[12:0]) - $signed({3'b000, quot_x}))
                                       : ($signed(CENTER_X[12:0]) + $signed({3'b000, quot_x}));
    wire signed [12:0] sy_raw = sign_y ? ($signed(CENTER_Y[12:0]) + $signed({3'b000, quot_y}))
                                       : ($signed(CENTER_Y[12:0]) - $signed({3'b000, quot_y}));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            bit_idx   <= 4'd0;
            sign_x    <= 1'b0;
            sign_y    <= 1'b0;
            z_eff_reg <= 17'd0;
            rem_x     <= 28'd0;
            rem_y     <= 28'd0;
            quot_x    <= 10'd0;
            quot_y    <= 10'd0;
            screen_x  <= 10'd0;
            screen_y  <= 9'd0;
            busy      <= 1'b0;
            done      <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        busy      <= 1'b1;
                        sign_x    <= x_in[15];
                        sign_y    <= y_in[15];
                        z_eff_reg <= z_eff_in;
                        rem_x     <= ({11'd0, abs_x} << FOCAL_SHIFT);
                        rem_y     <= ({11'd0, abs_y} << FOCAL_SHIFT);
                        quot_x    <= 10'd0;
                        quot_y    <= 10'd0;
                        bit_idx   <= 4'd9;
                        state     <= ST_DIV;
                    end else begin
                        busy <= 1'b0;
                    end
                end

                ST_DIV: begin
                    if (rem_x >= shifted_z) begin
                        rem_x           <= rem_x - shifted_z;
                        quot_x[bit_idx] <= 1'b1;
                    end
                    if (rem_y >= shifted_z) begin
                        rem_y           <= rem_y - shifted_z;
                        quot_y[bit_idx] <= 1'b1;
                    end

                    if (bit_idx == 4'd0) begin
                        state <= ST_CLAMP;
                    end else begin
                        bit_idx <= bit_idx - 4'd1;
                    end
                end

                ST_CLAMP: begin
                    if (sx_raw < 13'sd0)
                        screen_x <= 10'd0;
                    else if (sx_raw >= $signed(SCREEN_W[12:0]))
                        screen_x <= SCREEN_W[9:0] - 10'd1;
                    else
                        screen_x <= sx_raw[9:0];

                    if (sy_raw < 13'sd0)
                        screen_y <= 9'd0;
                    else if (sy_raw >= $signed(SCREEN_H[12:0]))
                        screen_y <= SCREEN_H[8:0] - 9'd1;
                    else
                        screen_y <= sy_raw[8:0];

                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
