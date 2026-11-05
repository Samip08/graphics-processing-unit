`timescale 1ns / 1ps

module compute_core #(
    parameter COLOR_W       = 12,
    parameter CORDIC_STAGES = 12,
    parameter SCREEN_W      = 640,
    parameter SCREEN_H      = 480
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire signed [15:0] v0_x,
    input  wire signed [15:0] v0_y,
    input  wire signed [15:0] v0_z,
    input  wire signed [15:0] v1_x,
    input  wire signed [15:0] v1_y,
    input  wire signed [15:0] v1_z,
    input  wire [COLOR_W-1:0] edge_color,
    input  wire signed [15:0] angle_x,
    input  wire signed [15:0] angle_y,
    input  wire signed [15:0] angle_z,
    input  wire               arb_grant,
    output wire               arb_req,
    output wire [9:0]         pixel_x,
    output wire [8:0]         pixel_y,
    output wire [COLOR_W-1:0] pixel_color,
    output reg                busy,
    output reg                done
);

    localparam [2:0] ST_IDLE        = 3'd0,
                     ST_ROT_V0      = 3'd1,
                     ST_PROJ0_ROTV1 = 3'd2,
                     ST_PROJ_V1     = 3'd3,
                     ST_RASTER      = 3'd4;

    reg [2:0]          state;
    reg signed [15:0]  rv1_x, rv1_y, rv1_z;
    reg signed [15:0]  rax, ray, raz;
    reg [COLOR_W-1:0]  rcolor;

    reg                rot_start;
    reg signed [15:0]  rot_xin, rot_yin, rot_zin;
    wire signed [15:0] rot_xout, rot_yout, rot_zout;
    wire               rot_busy, rot_done;

    reg                proj_start;
    reg signed [15:0]  proj_xin, proj_yin, proj_zin;
    wire [9:0]         proj_sx;
    wire [8:0]         proj_sy;
    wire               proj_busy, proj_done;

    reg [9:0]          scr_x0, scr_x1;
    reg [8:0]          scr_y0, scr_y1;
    reg                p0_done_flag, r1_done_flag;

    reg                rast_start;
    wire               rast_busy, rast_done;

    cordic_rotator #(
        .STAGES(CORDIC_STAGES)
    ) u_rotator (
        .clk     (clk),
        .rst_n   (rst_n),
        .start   (rot_start),
        .x_in    (rot_xin),
        .y_in    (rot_yin),
        .z_in    (rot_zin),
        .angle_x (rax),
        .angle_y (ray),
        .angle_z (raz),
        .x_out   (rot_xout),
        .y_out   (rot_yout),
        .z_out   (rot_zout),
        .busy    (rot_busy),
        .done    (rot_done)
    );

    depth_projector #(
        .SCREEN_W (SCREEN_W),
        .SCREEN_H (SCREEN_H),
        .CENTER_X (SCREEN_W >> 1),
        .CENTER_Y (SCREEN_H >> 1)
    ) u_projector (
        .clk      (clk),
        .rst_n    (rst_n),
        .start    (proj_start),
        .x_in     (proj_xin),
        .y_in     (proj_yin),
        .z_in     (proj_zin),
        .screen_x (proj_sx),
        .screen_y (proj_sy),
        .busy     (proj_busy),
        .done     (proj_done)
    );

    line_rasterizer #(
        .COLOR_W(COLOR_W)
    ) u_rasterizer (
        .clk         (clk),
        .rst_n       (rst_n),
        .start       (rast_start),
        .x0          (scr_x0),
        .y0          (scr_y0),
        .x1          (scr_x1),
        .y1          (scr_y1),
        .color_in    (rcolor),
        .pixel_ready (arb_grant),
        .pixel_x     (pixel_x),
        .pixel_y     (pixel_y),
        .pixel_color (pixel_color),
        .pixel_valid (arb_req),
        .busy        (rast_busy),
        .done        (rast_done)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= ST_IDLE;
            rv1_x        <= 16'sd0;
            rv1_y        <= 16'sd0;
            rv1_z        <= 16'sd0;
            rax          <= 16'sd0;
            ray          <= 16'sd0;
            raz          <= 16'sd0;
            rcolor       <= {COLOR_W{1'b0}};
            rot_start    <= 1'b0;
            rot_xin      <= 16'sd0;
            rot_yin      <= 16'sd0;
            rot_zin      <= 16'sd0;
            proj_start   <= 1'b0;
            proj_xin     <= 16'sd0;
            proj_yin     <= 16'sd0;
            proj_zin     <= 16'sd0;
            scr_x0       <= 10'd0;
            scr_y0       <= 9'd0;
            scr_x1       <= 10'd0;
            scr_y1       <= 9'd0;
            p0_done_flag <= 1'b0;
            r1_done_flag <= 1'b0;
            rast_start   <= 1'b0;
            busy         <= 1'b0;
            done         <= 1'b0;
        end else begin
            done       <= 1'b0;
            rot_start  <= 1'b0;
            proj_start <= 1'b0;
            rast_start <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        rv1_x     <= v1_x;
                        rv1_y     <= v1_y;
                        rv1_z     <= v1_z;
                        rax       <= angle_x;
                        ray       <= angle_y;
                        raz       <= angle_z;
                        rcolor    <= edge_color;
                        rot_xin   <= v0_x;
                        rot_yin   <= v0_y;
                        rot_zin   <= v0_z;
                        rot_start <= 1'b1;
                        busy      <= 1'b1;
                        state     <= ST_ROT_V0;
                    end else begin
                        busy <= 1'b0;
                    end
                end

                ST_ROT_V0: begin
                    if (rot_done) begin
                        proj_xin     <= rot_xout;
                        proj_yin     <= rot_yout;
                        proj_zin     <= rot_zout;
                        proj_start   <= 1'b1;
                        rot_xin      <= rv1_x;
                        rot_yin      <= rv1_y;
                        rot_zin      <= rv1_z;
                        rot_start    <= 1'b1;
                        p0_done_flag <= 1'b0;
                        r1_done_flag <= 1'b0;
                        state        <= ST_PROJ0_ROTV1;
                    end
                end

                ST_PROJ0_ROTV1: begin
                    if (proj_done) begin
                        scr_x0       <= proj_sx;
                        scr_y0       <= proj_sy;
                        p0_done_flag <= 1'b1;
                    end
                    if (rot_done) begin
                        proj_xin     <= rot_xout;
                        proj_yin     <= rot_yout;
                        proj_zin     <= rot_zout;
                        r1_done_flag <= 1'b1;
                    end
                    if ((p0_done_flag || proj_done) && (r1_done_flag || rot_done)) begin
                        proj_start <= 1'b1;
                        state      <= ST_PROJ_V1;
                    end
                end

                ST_PROJ_V1: begin
                    if (proj_done) begin
                        scr_x1     <= proj_sx;
                        scr_y1     <= proj_sy;
                        rast_start <= 1'b1;
                        state      <= ST_RASTER;
                    end
                end

                ST_RASTER: begin
                    if (rast_done) begin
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
