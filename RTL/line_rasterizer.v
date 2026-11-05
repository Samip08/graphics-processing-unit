`timescale 1ns / 1ps

module line_rasterizer #(
    parameter COLOR_W = 12
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire [9:0]         x0,
    input  wire [8:0]         y0,
    input  wire [9:0]         x1,
    input  wire [8:0]         y1,
    input  wire [COLOR_W-1:0] color_in,
    input  wire               pixel_ready,
    output reg  [9:0]         pixel_x,
    output reg  [8:0]         pixel_y,
    output reg  [COLOR_W-1:0] pixel_color,
    output reg                pixel_valid,
    output reg                busy,
    output reg                done
);

    reg [9:0]         target_x;
    reg [8:0]         target_y;
    reg signed [13:0] dx;
    reg signed [13:0] dy;
    reg signed [13:0] err;
    reg               sx_pos;
    reg               sy_pos;

    wire signed [13:0] dx_init = (x1 >= x0) ? $signed({4'd0, x1 - x0}) : $signed({4'd0, x0 - x1});
    wire signed [13:0] dy_abs  = (y1 >= y0) ? $signed({5'd0, y1 - y0}) : $signed({5'd0, y0 - y1});
    wire signed [13:0] dy_init = -dy_abs;

    wire signed [13:0] e2 = err <<< 1;
    wire               step_x = (e2 >= dy);
    wire               step_y = (e2 <= dx);
    wire signed [13:0] err_after_x = step_x ? (err + dy) : err;
    wire signed [13:0] err_next    = step_y ? (err_after_x + dx) : err_after_x;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            target_x    <= 10'd0;
            target_y    <= 9'd0;
            dx          <= 14'sd0;
            dy          <= 14'sd0;
            err         <= 14'sd0;
            sx_pos      <= 1'b0;
            sy_pos      <= 1'b0;
            pixel_x     <= 10'd0;
            pixel_y     <= 9'd0;
            pixel_color <= {COLOR_W{1'b0}};
            pixel_valid <= 1'b0;
            busy        <= 1'b0;
            done        <= 1'b0;
        end else begin
            done <= 1'b0;

            if (!busy) begin
                if (start) begin
                    pixel_x     <= x0;
                    pixel_y     <= y0;
                    target_x    <= x1;
                    target_y    <= y1;
                    pixel_color <= color_in;
                    dx          <= dx_init;
                    dy          <= dy_init;
                    err         <= dx_init + dy_init;
                    sx_pos      <= (x0 < x1);
                    sy_pos      <= (y0 < y1);
                    pixel_valid <= 1'b1;
                    busy        <= 1'b1;
                end
            end else if (pixel_valid && pixel_ready) begin
                if ((pixel_x == target_x) && (pixel_y == target_y)) begin
                    pixel_valid <= 1'b0;
                    busy        <= 1'b0;
                    done        <= 1'b1;
                end else begin
                    if (step_x) begin
                        pixel_x <= sx_pos ? (pixel_x + 10'd1) : (pixel_x - 10'd1);
                    end
                    if (step_y) begin
                        pixel_y <= sy_pos ? (pixel_y + 9'd1) : (pixel_y - 9'd1);
                    end
                    err <= err_next;
                end
            end
        end
    end

endmodule
