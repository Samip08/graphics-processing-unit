`timescale 1ns / 1ps

module tb_line_rasterizer;

    localparam COLOR_W = 12;

    reg                clk;
    reg                rst_n;
    reg                start;
    reg  [9:0]         x0;
    reg  [8:0]         y0;
    reg  [9:0]         x1;
    reg  [8:0]         y1;
    reg  [COLOR_W-1:0] color_in;
    reg                pixel_ready;
    wire [9:0]         pixel_x;
    wire [8:0]         pixel_y;
    wire [COLOR_W-1:0] pixel_color;
    wire               pixel_valid;
    wire               busy;
    wire               done;

    line_rasterizer #(
        .COLOR_W(COLOR_W)
    ) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .x0         (x0),
        .y0         (y0),
        .x1         (x1),
        .y1         (y1),
        .color_in   (color_in),
        .pixel_ready(pixel_ready),
        .pixel_x    (pixel_x),
        .pixel_y    (pixel_y),
        .pixel_color(pixel_color),
        .pixel_valid(pixel_valid),
        .busy       (busy),
        .done       (done)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    reg [9:0] exp_px [0:1023];
    reg [8:0] exp_py [0:1023];
    integer   exp_len;

    // Golden all-integer Bresenham line generator matching INTERFACES.md Section 2.3 & 3.2
    task automatic build_golden_line(
        input [9:0] lx0,
        input [8:0] ly0,
        input [9:0] lx1,
        input [8:0] ly1
    );
        integer cx, cy, ex1, ey1;
        integer dx, dy, sx, sy, err, e2;
        begin
            cx  = lx0;
            cy  = ly0;
            ex1 = lx1;
            ey1 = ly1;
            dx  = (ex1 >= cx) ? (ex1 - cx) : (cx - ex1);
            dy  = -((ey1 >= cy) ? (ey1 - cy) : (cy - ey1));
            sx  = (cx < ex1) ? 1 : -1;
            sy  = (cy < ey1) ? 1 : -1;
            err = dx + dy;

            exp_len = 0;
            forever begin
                exp_px[exp_len] = cx[9:0];
                exp_py[exp_len] = cy[8:0];
                exp_len = exp_len + 1;
                if (cx == ex1 && cy == ey1) begin
                    disable build_golden_line;
                end
                e2 = err * 2;
                if (e2 >= dy) begin
                    err = err + dy;
                    cx  = cx + sx;
                end
                if (e2 <= dx) begin
                    err = err + dx;
                    cy  = cy + sy;
                end
            end
        end
    endtask

    reg [15:0] lfsr;

    task automatic run_line_test(
        input [255:0]       label,
        input [9:0]         lx0,
        input [8:0]         ly0,
        input [9:0]         lx1,
        input [8:0]         ly1,
        input [COLOR_W-1:0] lcol,
        input integer       stall_mode // 0 = always ready, 1 = periodic stall, 2 = random LFSR stall
    );
        integer idx;
        integer cyc;
        integer adx, ady, expected_count;
        reg [9:0] held_x;
        reg [8:0] held_y;
        reg [COLOR_W-1:0] held_col;
        reg holding;
        begin
            build_golden_line(lx0, ly0, lx1, ly1);
            adx = (lx1 >= lx0) ? (lx1 - lx0) : (lx0 - lx1);
            ady = (ly1 >= ly0) ? (ly1 - ly0) : (ly0 - ly1);
            expected_count = ((adx > ady) ? adx : ady) + 1;

            if (exp_len !== expected_count) begin
                $display("FAIL [%0s]: Golden length %0d != max(dx,dy)+1 (%0d)", label, exp_len, expected_count);
                $fatal(1, "tb_line_rasterizer internal golden error");
            end

            @(negedge clk);
            x0          = lx0;
            y0          = ly0;
            x1          = lx1;
            y1          = ly1;
            color_in    = lcol;
            pixel_ready = 1'b0;
            start       = 1'b1;
            @(negedge clk);
            start       = 1'b0;

            idx     = 0;
            cyc     = 0;
            holding = 1'b0;

            while (done !== 1'b1 && cyc < 5000) begin
                // Set pixel_ready on negedge clk
                @(negedge clk);
                if (stall_mode == 0) begin
                    pixel_ready = 1'b1;
                end else if (stall_mode == 1) begin
                    pixel_ready = ((cyc % 3) == 0) ? 1'b1 : 1'b0;
                end else begin
                    lfsr = {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
                    pixel_ready = lfsr[0];
                end

                // Check signals just before posedge clk
                #1;
                if (pixel_valid === 1'b1) begin
                    if (holding) begin
                        if (pixel_x !== held_x || pixel_y !== held_y || pixel_color !== held_col) begin
                            $display("FAIL [%0s]: Pixel mutated during stall! held=(%0d,%0d,0x%03h) cur=(%0d,%0d,0x%03h)",
                                     label, held_x, held_y, held_col, pixel_x, pixel_y, pixel_color);
                            $fatal(1, "tb_line_rasterizer backpressure stability violation");
                        end
                    end
                    if (pixel_ready === 1'b1) begin
                        if (idx >= exp_len) begin
                            $display("FAIL [%0s]: Extra pixel emitted beyond expected length %0d", label, exp_len);
                            $fatal(1, "tb_line_rasterizer extra pixel");
                        end
                        if (pixel_x !== exp_px[idx] || pixel_y !== exp_py[idx] || pixel_color !== lcol) begin
                            $display("FAIL [%0s]: Pixel %0d mismatch: got (%0d,%0d,0x%03h), exp (%0d,%0d,0x%03h)",
                                     label, idx, pixel_x, pixel_y, pixel_color, exp_px[idx], exp_py[idx], lcol);
                            $fatal(1, "tb_line_rasterizer pixel sequence mismatch");
                        end
                        idx     = idx + 1;
                        holding = 1'b0;
                    end else begin
                        held_x   = pixel_x;
                        held_y   = pixel_y;
                        held_col = pixel_color;
                        holding  = 1'b1;
                    end
                end

                @(posedge clk);
                #1;
                cyc = cyc + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL [%0s]: Timeout waiting for done", label);
                $fatal(1, "tb_line_rasterizer timeout");
            end
            if (busy !== 1'b0 || pixel_valid !== 1'b0) begin
                $display("FAIL [%0s]: busy=%b pixel_valid=%b on done cycle", label, busy, pixel_valid);
                $fatal(1, "tb_line_rasterizer done handshake violation");
            end
            if (idx !== exp_len) begin
                $display("FAIL [%0s]: Emitted %0d pixels, expected %0d", label, idx, exp_len);
                $fatal(1, "tb_line_rasterizer pixel count mismatch");
            end

            $display("PASS [%0s]: (%0d,%0d)->(%0d,%0d) emitted %0d pixels (stall_mode=%0d, cycles=%0d)",
                     label, lx0, ly0, lx1, ly1, idx, stall_mode, cyc);

            @(posedge clk);
            #1;
            if (done !== 1'b0) begin
                $display("FAIL [%0s]: done stayed high >1 cycle", label);
                $fatal(1, "tb_line_rasterizer multi-cycle done");
            end
        end
    endtask

    initial begin
        $display("==================================================");
        $display("  TB: tb_line_rasterizer (8 Octants & Backpressure)");
        $display("==================================================");

        lfsr        = 16'hACE1;
        rst_n       = 1'b0;
        start       = 1'b0;
        x0          = 10'd0;
        y0          = 9'd0;
        x1          = 10'd0;
        y1          = 9'd0;
        color_in    = 12'h000;
        pixel_ready = 1'b1;

        repeat (4) @(posedge clk);
        #1;
        if (busy !== 1'b0 || done !== 1'b0 || pixel_valid !== 1'b0) begin
            $display("FAIL [Reset]: busy=%b done=%b pixel_valid=%b", busy, done, pixel_valid);
            $fatal(1, "tb_line_rasterizer reset check failed");
        end
        @(negedge clk);
        rst_n = 1'b1;

        // Degenerate single-point line (x0==x1 && y0==y1) with stall
        run_line_test("SinglePoint_Stall",    10'd320, 9'd240, 10'd320, 9'd240, 12'hFFF, 1);

        // Horizontal and Vertical lines
        run_line_test("Horiz_LeftToRight",    10'd100, 9'd200, 10'd150, 9'd200, 12'hF00, 0);
        run_line_test("Horiz_RightToLeft",    10'd150, 9'd200, 10'd100, 9'd200, 12'h0F0, 1);
        run_line_test("Vert_TopToBot",        10'd300, 9'd50,  10'd300, 9'd110, 12'h00F, 0);
        run_line_test("Vert_BotToTop",        10'd300, 9'd110, 10'd300, 9'd50,  12'hFF0, 1);

        // 45-degree diagonals
        run_line_test("Diag45_SE",            10'd100, 9'd100, 10'd140, 9'd140, 12'h0FF, 0);
        run_line_test("Diag45_NW_Stall",      10'd140, 9'd140, 10'd100, 9'd100, 12'hF0F, 2);

        // All 8 Octants (shallow & steep) with backpressure stalls
        run_line_test("Octant0_Shallow_SE",   10'd50,  9'd50,  10'd110, 9'd75,  12'h123, 2);
        run_line_test("Octant1_Steep_SE",     10'd50,  9'd50,  10'd75,  9'd110, 12'h234, 2);
        run_line_test("Octant2_Steep_SW",     10'd200, 9'd50,  10'd175, 9'd110, 12'h345, 2);
        run_line_test("Octant3_Shallow_SW",   10'd200, 9'd50,  10'd140, 9'd75,  12'h456, 2);
        run_line_test("Octant4_Shallow_NW",   10'd200, 9'd200, 10'd140, 9'd175, 12'h567, 2);
        run_line_test("Octant5_Steep_NW",     10'd200, 9'd200, 10'd175, 9'd140, 12'h678, 2);
        run_line_test("Octant6_Steep_NE",     10'd50,  9'd200, 10'd75,  9'd140, 12'h789, 2);
        run_line_test("Octant7_Shallow_NE",   10'd50,  9'd200, 10'd110, 9'd175, 12'h89A, 2);

        // Full-viewport diagonal testing 14-bit signed e2 overflow guard (CRITICAL-1)
        run_line_test("FullScreen_0_to_639",  10'd0,   9'd0,   10'd639, 9'd479, 12'hABC, 0);

        $display("PASS: tb_line_rasterizer ALL TESTS PASSED.");
        $finish;
    end

endmodule
