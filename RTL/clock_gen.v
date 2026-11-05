`timescale 1ns / 1ps

module clock_gen #(
    parameter DIV_FACTOR = 2
)(
    input  wire clk_sys,
    input  wire rst_n,
    input  wire vga_vsync_async,
    output reg  clk_vga,
    output reg  pix_stb,
    output reg  vsync_rising_sys
);

    localparam integer HALF_DIV = (DIV_FACTOR >= 2) ? (DIV_FACTOR >> 1) : 1;

    reg [15:0] div_cnt;
    reg [2:0]  vsync_sync;

    always @(posedge clk_sys or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt          <= 16'd0;
            clk_vga          <= 1'b0;
            pix_stb          <= 1'b0;
            vsync_sync       <= 3'b000;
            vsync_rising_sys <= 1'b0;
        end else begin
            if (DIV_FACTOR <= 1) begin
                div_cnt <= 16'd0;
                clk_vga <= 1'b1;
                pix_stb <= 1'b1;
            end else begin
                if (div_cnt == DIV_FACTOR[15:0] - 16'd1)
                    div_cnt <= 16'd0;
                else
                    div_cnt <= div_cnt + 16'd1;

                clk_vga <= (div_cnt < HALF_DIV[15:0]);
                pix_stb <= (div_cnt == 16'd0);
            end

            vsync_sync       <= {vsync_sync[1:0], vga_vsync_async};
            vsync_rising_sys <= (vsync_sync[1] && !vsync_sync[2]);
        end
    end

endmodule
