`timescale 1ns / 1ps

module cordic_2d_unit #(
    parameter STAGES = 12
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire signed [15:0] x_in,
    input  wire signed [15:0] y_in,
    input  wire signed [15:0] angle_in,
    output reg  signed [15:0] x_out,
    output reg  signed [15:0] y_out,
    output reg                busy,
    output reg                done
);

    function automatic signed [15:0] atan_lut(input [3:0] idx);
        begin
            case (idx)
                4'd0:  atan_lut = 16'sd8192;
                4'd1:  atan_lut = 16'sd4836;
                4'd2:  atan_lut = 16'sd2555;
                4'd3:  atan_lut = 16'sd1297;
                4'd4:  atan_lut = 16'sd651;
                4'd5:  atan_lut = 16'sd326;
                4'd6:  atan_lut = 16'sd163;
                4'd7:  atan_lut = 16'sd81;
                4'd8:  atan_lut = 16'sd41;
                4'd9:  atan_lut = 16'sd20;
                4'd10: atan_lut = 16'sd10;
                4'd11: atan_lut = 16'sd5;
                default: atan_lut = 16'sd0;
            endcase
        end
    endfunction

    localparam [1:0] ST_IDLE  = 2'd0,
                     ST_ITER  = 2'd1,
                     ST_SCALE = 2'd2;

    reg [1:0]         state;
    reg [3:0]         iter;
    reg signed [19:0] xr, yr;
    reg signed [15:0] zr;

    wire signed [19:0] wx = {{4{x_in[15]}}, x_in};
    wire signed [19:0] wy = {{4{y_in[15]}}, y_in};

    wire signed [19:0] x_shift = xr >>> iter;
    wire signed [19:0] y_shift = yr >>> iter;

    wire signed [19:0] x_scaled = (xr >>> 1) + (xr >>> 4) + (xr >>> 5) + (xr >>> 6) - (xr >>> 9);
    wire signed [19:0] y_scaled = (yr >>> 1) + (yr >>> 4) + (yr >>> 5) + (yr >>> 6) - (yr >>> 9);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            iter  <= 4'd0;
            xr    <= 20'sd0;
            yr    <= 20'sd0;
            zr    <= 16'sd0;
            x_out <= 16'sd0;
            y_out <= 16'sd0;
            busy  <= 1'b0;
            done  <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                ST_IDLE: begin
                    if (start) begin
                        busy <= 1'b1;
                        iter <= 4'd0;
                        if (angle_in > 16'sd16384) begin
                            xr <= -wy;
                            yr <= wx;
                            zr <= angle_in - 16'sd16384;
                        end else if (angle_in < -16'sd16384) begin
                            xr <= wy;
                            yr <= -wx;
                            zr <= angle_in + 16'sd16384;
                        end else begin
                            xr <= wx;
                            yr <= wy;
                            zr <= angle_in;
                        end
                        state <= ST_ITER;
                    end else begin
                        busy <= 1'b0;
                    end
                end

                ST_ITER: begin
                    if (zr >= 16'sd0) begin
                        xr <= xr - y_shift;
                        yr <= yr + x_shift;
                        zr <= zr - atan_lut(iter);
                    end else begin
                        xr <= xr + y_shift;
                        yr <= yr - x_shift;
                        zr <= zr + atan_lut(iter);
                    end

                    if (iter == STAGES[3:0] - 4'd1) begin
                        state <= ST_SCALE;
                    end else begin
                        iter <= iter + 4'd1;
                    end
                end

                ST_SCALE: begin
                    if (x_scaled > 20'sd32767)
                        x_out <= 16'sd32767;
                    else if (x_scaled < -20'sd32768)
                        x_out <= -16'sd32768;
                    else
                        x_out <= x_scaled[15:0];

                    if (y_scaled > 20'sd32767)
                        y_out <= 16'sd32767;
                    else if (y_scaled < -20'sd32768)
                        y_out <= -16'sd32768;
                    else
                        y_out <= y_scaled[15:0];
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule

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

    localparam [2:0] ST_IDLE   = 3'd0,
                     ST_AXIS_X = 3'd1,
                     ST_WAIT_X = 3'd2,
                     ST_AXIS_Y = 3'd3,
                     ST_WAIT_Y = 3'd4,
                     ST_AXIS_Z = 3'd5,
                     ST_WAIT_Z = 3'd6;

    reg [2:0]         state;
    reg signed [15:0] vx, vy, vz;
    reg signed [15:0] ax_reg, ay_reg, az_reg;

    reg               c2d_start;
    reg signed [15:0] c2d_x_in, c2d_y_in, c2d_ang_in;
    wire signed [15:0] c2d_x_out, c2d_y_out;
    wire              c2d_busy, c2d_done;

    cordic_2d_unit #(
        .STAGES(STAGES)
    ) u_cordic_2d (
        .clk      (clk),
        .rst_n    (rst_n),
        .start    (c2d_start),
        .x_in     (c2d_x_in),
        .y_in     (c2d_y_in),
        .angle_in (c2d_ang_in),
        .x_out    (c2d_x_out),
        .y_out    (c2d_y_out),
        .busy     (c2d_busy),
        .done     (c2d_done)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_IDLE;
            vx         <= 16'sd0;
            vy         <= 16'sd0;
            vz         <= 16'sd0;
            ax_reg     <= 16'sd0;
            ay_reg     <= 16'sd0;
            az_reg     <= 16'sd0;
            c2d_start  <= 1'b0;
            c2d_x_in   <= 16'sd0;
            c2d_y_in   <= 16'sd0;
            c2d_ang_in <= 16'sd0;
            x_out      <= 16'sd0;
            y_out      <= 16'sd0;
            z_out      <= 16'sd0;
            busy       <= 1'b0;
            done       <= 1'b0;
        end else begin
            done      <= 1'b0;
            c2d_start <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        vx     <= x_in;
                        vy     <= y_in;
                        vz     <= z_in;
                        ax_reg <= angle_x;
                        ay_reg <= angle_y;
                        az_reg <= angle_z;
                        busy   <= 1'b1;
                        state  <= ST_AXIS_X;
                    end else begin
                        busy <= 1'b0;
                    end
                end

                ST_AXIS_X: begin
                    c2d_x_in   <= vy;
                    c2d_y_in   <= vz;
                    c2d_ang_in <= ax_reg;
                    c2d_start  <= 1'b1;
                    state      <= ST_WAIT_X;
                end

                ST_WAIT_X: begin
                    if (c2d_done) begin
                        vy    <= c2d_x_out;
                        vz    <= c2d_y_out;
                        state <= ST_AXIS_Y;
                    end
                end

                ST_AXIS_Y: begin
                    c2d_x_in   <= vx;
                    c2d_y_in   <= vz;
                    c2d_ang_in <= ay_reg;
                    c2d_start  <= 1'b1;
                    state      <= ST_WAIT_Y;
                end

                ST_WAIT_Y: begin
                    if (c2d_done) begin
                        vx    <= c2d_x_out;
                        vz    <= c2d_y_out;
                        state <= ST_AXIS_Z;
                    end
                end

                ST_AXIS_Z: begin
                    c2d_x_in   <= vx;
                    c2d_y_in   <= vy;
                    c2d_ang_in <= az_reg;
                    c2d_start  <= 1'b1;
                    state      <= ST_WAIT_Z;
                end

                ST_WAIT_Z: begin
                    if (c2d_done) begin
                        x_out <= c2d_x_out;
                        y_out <= c2d_y_out;
                        z_out <= vz;
                        busy  <= 1'b0;
                        done  <= 1'b1;
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
