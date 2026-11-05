`timescale 1ns / 1ps

module tb_compute_core;

    localparam COLOR_W       = 12;
    localparam CORDIC_STAGES = 12;
    localparam SCREEN_W      = 640;
    localparam SCREEN_H      = 480;

    reg                clk;
    reg                rst_n;
    reg                start;
    reg  signed [15:0] v0_x, v0_y, v0_z;
    reg  signed [15:0] v1_x, v1_y, v1_z;
    reg  [COLOR_W-1:0] edge_color;
    reg  signed [15:0] angle_x, angle_y, angle_z;
    reg                arb_grant;

    wire               arb_req;
    wire [9:0]         pixel_x;
    wire [8:0]         pixel_y;
    wire [COLOR_W-1:0] pixel_color;
    wire               busy;
    wire               done;

    compute_core #(
        .COLOR_W      (COLOR_W),
        .CORDIC_STAGES(CORDIC_STAGES),
        .SCREEN_W     (SCREEN_W),
        .SCREEN_H     (SCREEN_H)
    ) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .v0_x       (v0_x),
        .v0_y       (v0_y),
        .v0_z       (v0_z),
        .v1_x       (v1_x),
        .v1_y       (v1_y),
        .v1_z       (v1_z),
        .edge_color (edge_color),
        .angle_x    (angle_x),
        .angle_y    (angle_y),
        .angle_z    (angle_z),
        .arb_grant  (arb_grant),
        .arb_req    (arb_req),
        .pixel_x    (pixel_x),
        .pixel_y    (pixel_y),
        .pixel_color(pixel_color),
        .busy       (busy),
        .done       (done)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    reg signed [15:0] atan_table [0:11];

    task automatic cordic_2d_golden(
        input  signed [19:0] u_in,
        input  signed [19:0] v_in,
        input  signed [15:0] theta,
        output signed [19:0] u_out,
        output signed [19:0] v_out
    );
        reg signed [19:0] u, v, du, dv, z_ang;
        integer stg;
        begin
            if (theta > 16'sd16384) begin
                u     = -v_in;
                v     =  u_in;
                z_ang = $signed({{4{theta[15]}}, theta}) - 20'sd16384;
            end else if (theta < -16'sd16384) begin
                u     =  v_in;
                v     = -u_in;
                z_ang = $signed({{4{theta[15]}}, theta}) + 20'sd16384;
            end else begin
                u     =  u_in;
                v     =  v_in;
                z_ang = $signed({{4{theta[15]}}, theta});
            end
            for (stg = 0; stg < CORDIC_STAGES; stg = stg + 1) begin
                du = v >>> stg;
                dv = u >>> stg;
                if (z_ang >= 0) begin
                    u     = u - du;
                    v     = v + dv;
                    z_ang = z_ang - $signed({{4{atan_table[stg][15]}}, atan_table[stg]});
                end else begin
                    u     = u + du;
                    v     = v - dv;
                    z_ang = z_ang + $signed({{4{atan_table[stg][15]}}, atan_table[stg]});
                end
            end
            u_out = (u >>> 1) + (u >>> 4) + (u >>> 5) + (u >>> 6) - (u >>> 9);
            v_out = (v >>> 1) + (v >>> 4) + (v >>> 5) + (v >>> 6) - (v >>> 9);
        end
    endtask

    task automatic rotate_and_project_golden(
        input  signed [15:0] xi,
        input  signed [15:0] yi,
        input  signed [15:0] zi,
        input  signed [15:0] ax,
        input  signed [15:0] ay,
        input  signed [15:0] az,
        input  integer       axis1_zx_mode,
        output [9:0]         scr_x,
        output [8:0]         scr_y
    );
        reg signed [19:0] xw, yw, zw, u_r, v_r;
        reg signed [15:0] xr, yr, zr;
        integer z_sum, z_eff, abs_x, abs_y, qx, qy, sx, sy;
        begin
            xw = {{4{xi[15]}}, xi};
            yw = {{4{yi[15]}}, yi};
            zw = {{4{zi[15]}}, zi};

            cordic_2d_golden(yw, zw, ax, u_r, v_r);
            yw = u_r; zw = v_r;

            if (axis1_zx_mode == 1) begin
                cordic_2d_golden(zw, xw, ay, u_r, v_r);
                zw = u_r; xw = v_r;
            end else begin
                cordic_2d_golden(xw, zw, ay, u_r, v_r);
                xw = u_r; zw = v_r;
            end

            cordic_2d_golden(xw, yw, az, u_r, v_r);
            xw = u_r; yw = v_r;

            xr = xw[15:0];
            yr = yw[15:0];
            zr = zw[15:0];

            z_sum = 1024 + zr;
            z_eff = (z_sum < 256) ? 256 : z_sum;
            abs_x = (xr < 0) ? -xr : xr;
            abs_y = (yr < 0) ? -yr : yr;
            qx    = (abs_x << 9) / z_eff;
            qy    = (abs_y << 9) / z_eff;
            if (qx > 1023) qx = 1023;
            if (qy > 1023) qy = 1023;

            sx = (xr < 0) ? (320 - qx) : (320 + qx);
            sy = (yr < 0) ? (240 + qy) : (240 - qy);

            if (sx < 0)   sx = 0;
            if (sx > 639) sx = 639;
            if (sy < 0)   sy = 0;
            if (sy > 479) sy = 479;

            scr_x = sx[9:0];
            scr_y = sy[8:0];
        end
    endtask

    reg [9:0] exp_px0 [0:1023], exp_px1 [0:1023];
    reg [8:0] exp_py0 [0:1023], exp_py1 [0:1023];
    integer   exp_len0, exp_len1;

    task automatic build_golden_line(
        input  [9:0]   lx0,
        input  [8:0]   ly0,
        input  [9:0]   lx1,
        input  [8:0]   ly1,
        input  integer slot
    );
        integer cx, cy, ex1, ey1;
        integer dx, dy, sx, sy, err, e2, len;
        begin
            cx  = lx0; cy  = ly0;
            ex1 = lx1; ey1 = ly1;
            dx  = (ex1 >= cx) ? (ex1 - cx) : (cx - ex1);
            dy  = -((ey1 >= cy) ? (ey1 - cy) : (cy - ey1));
            sx  = (cx < ex1) ? 1 : -1;
            sy  = (cy < ey1) ? 1 : -1;
            err = dx + dy;
            len = 0;
            forever begin
                if (slot == 0) begin
                    exp_px0[len] = cx[9:0];
                    exp_py0[len] = cy[8:0];
                end else begin
                    exp_px1[len] = cx[9:0];
                    exp_py1[len] = cy[8:0];
                end
                len = len + 1;
                if (cx == ex1 && cy == ey1) begin
                    if (slot == 0) exp_len0 = len;
                    else           exp_len1 = len;
                    disable build_golden_line;
                end
                e2 = err * 2;
                if (e2 >= dy) begin err = err + dy; cx = cx + sx; end
                if (e2 <= dx) begin err = err + dx; cy = cy + sy; end
            end
        end
    endtask

    reg [15:0] lfsr;
    reg [9:0]  cap_px [0:1023];
    reg [8:0]  cap_py [0:1023];
    integer    cap_len;

    task automatic run_core_test(
        input [255:0]       label,
        input signed [15:0] x0i, input signed [15:0] y0i, input signed [15:0] z0i,
        input signed [15:0] x1i, input signed [15:0] y1i, input signed [15:0] z1i,
        input [COLOR_W-1:0] col,
        input signed [15:0] ax,  input signed [15:0] ay,  input signed [15:0] az,
        input integer       backpressure_en
    );
        reg [9:0] sx0_a, sx1_a, sx0_b, sx1_b;
        reg [8:0] sy0_a, sy1_a, sy0_b, sy1_b;
        reg [9:0] held_x;
        reg [8:0] held_y;
        reg [COLOR_W-1:0] held_c;
        reg holding;
        integer cyc, i, match0, match1;
        begin
            rotate_and_project_golden(x0i, y0i, z0i, ax, ay, az, 0, sx0_a, sy0_a);
            rotate_and_project_golden(x1i, y1i, z1i, ax, ay, az, 0, sx1_a, sy1_a);
            build_golden_line(sx0_a, sy0_a, sx1_a, sy1_a, 0);

            rotate_and_project_golden(x0i, y0i, z0i, ax, ay, az, 1, sx0_b, sy0_b);
            rotate_and_project_golden(x1i, y1i, z1i, ax, ay, az, 1, sx1_b, sy1_b);
            build_golden_line(sx0_b, sy0_b, sx1_b, sy1_b, 1);

            @(negedge clk);
            v0_x       = x0i; v0_y = y0i; v0_z = z0i;
            v1_x       = x1i; v1_y = y1i; v1_z = z1i;
            edge_color = col;
            angle_x    = ax;  angle_y = ay; angle_z = az;
            arb_grant  = 1'b0;
            start      = 1'b1;
            @(negedge clk);
            start      = 1'b0;

            cap_len = 0;
            cyc     = 0;
            holding = 1'b0;

            while (done !== 1'b1 && cyc < 5000) begin
                @(negedge clk);
                if (backpressure_en == 0) begin
                    arb_grant = 1'b1;
                end else begin
                    lfsr = {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
                    arb_grant = lfsr[0];
                end

                #1;
                if (arb_req === 1'b1) begin
                    if (busy !== 1'b1) begin
                        $display("FAIL [%0s]: arb_req=1 while busy=0", label);
                        $fatal(1, "tb_compute_core busy/arb_req violation");
                    end
                    if (holding) begin
                        if (pixel_x !== held_x || pixel_y !== held_y || pixel_color !== held_c) begin
                            $display("FAIL [%0s]: Pixel mutated while arb_grant=0!", label);
                            $fatal(1, "tb_compute_core backpressure stability failure");
                        end
                    end
                    if (arb_grant === 1'b1) begin
                        if (pixel_color !== col) begin
                            $display("FAIL [%0s]: pixel_color=0x%03h != exp 0x%03h", label, pixel_color, col);
                            $fatal(1, "tb_compute_core color mismatch");
                        end
                        cap_px[cap_len] = pixel_x;
                        cap_py[cap_len] = pixel_y;
                        cap_len         = cap_len + 1;
                        holding         = 1'b0;
                    end else begin
                        held_x  = pixel_x;
                        held_y  = pixel_y;
                        held_c  = pixel_color;
                        holding = 1'b1;
                    end
                end

                @(posedge clk);
                #1;
                cyc = cyc + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL [%0s]: Timeout waiting for done", label);
                $fatal(1, "tb_compute_core timeout");
            end
            if (busy !== 1'b0 || arb_req !== 1'b0) begin
                $display("FAIL [%0s]: busy=%b arb_req=%b on done cycle", label, busy, arb_req);
                $fatal(1, "tb_compute_core done handshake failure");
            end

            match0 = (cap_len == exp_len0) ? 1 : 0;
            for (i = 0; i < cap_len && match0 == 1; i = i + 1) begin
                if (cap_px[i] !== exp_px0[i] || cap_py[i] !== exp_py0[i]) match0 = 0;
            end

            match1 = (cap_len == exp_len1) ? 1 : 0;
            for (i = 0; i < cap_len && match1 == 1; i = i + 1) begin
                if (cap_px[i] !== exp_px1[i] || cap_py[i] !== exp_py1[i]) match1 = 0;
            end

            if (match0 == 0 && match1 == 0) begin
                $display("FAIL [%0s]: Captured pixel stream (len=%0d, start=(%0d,%0d), end=(%0d,%0d)) did not match golden (len0=%0d, start0=(%0d,%0d)->(%0d,%0d))",
                         label, cap_len, cap_px[0], cap_py[0], cap_px[cap_len-1], cap_py[cap_len-1],
                         exp_len0, sx0_a, sy0_a, sx1_a, sy1_a);
                $fatal(1, "tb_compute_core golden stream mismatch");
            end

            $display("PASS [%0s]: (%0d,%0d)->(%0d,%0d) emitted %0d pixels with backpressure=%0d in %0d cycles",
                     label, cap_px[0], cap_py[0], cap_px[cap_len-1], cap_py[cap_len-1], cap_len, backpressure_en, cyc);

            @(posedge clk);
            #1;
            if (done !== 1'b0) begin
                $display("FAIL [%0s]: done high >1 cycle", label);
                $fatal(1, "tb_compute_core multi-cycle done");
            end
        end
    endtask

    initial begin
        $display("==================================================");
        $display("  TB: tb_compute_core (End-to-End 3D Edge Core)   ");
        $display("==================================================");

        atan_table[0]  = 16'sd8192;
        atan_table[1]  = 16'sd4836;
        atan_table[2]  = 16'sd2555;
        atan_table[3]  = 16'sd1297;
        atan_table[4]  = 16'sd651;
        atan_table[5]  = 16'sd326;
        atan_table[6]  = 16'sd163;
        atan_table[7]  = 16'sd81;
        atan_table[8]  = 16'sd41;
        atan_table[9]  = 16'sd20;
        atan_table[10] = 16'sd10;
        atan_table[11] = 16'sd5;

        lfsr       = 16'hBEEF;
        rst_n      = 1'b0;
        start      = 1'b0;
        v0_x       = 16'sd0; v0_y = 16'sd0; v0_z = 16'sd0;
        v1_x       = 16'sd0; v1_y = 16'sd0; v1_z = 16'sd0;
        edge_color = 12'h000;
        angle_x    = 16'sd0; angle_y = 16'sd0; angle_z = 16'sd0;
        arb_grant  = 1'b1;

        repeat (4) @(posedge clk);
        #1;
        if (busy !== 1'b0 || done !== 1'b0 || arb_req !== 1'b0) begin
            $display("FAIL [Reset]: busy=%b done=%b arb_req=%b", busy, done, arb_req);
            $fatal(1, "tb_compute_core reset check failed");
        end
        @(negedge clk);
        rst_n = 1'b1;

        // 1. Identity rotation, diagonal edge, no backpressure
        run_core_test("Identity_Diag_NoStall",
                      -16'sd256, -16'sd256, 16'sd0,
                       16'sd256,  16'sd256, 16'sd0,
                      12'h0FF, 16'sd0, 16'sd0, 16'sd0, 0);

        // 2. 3-axis Euler rotation with randomized arb_grant backpressure
        run_core_test("Euler3D_CubeEdge_RandBackpressure",
                      -16'sd256, -16'sd256, 16'sd256,
                       16'sd256, -16'sd256, 16'sd256,
                      12'hF0F, 16'sd2048, 16'sd4096, 16'sd1024, 1);

        // 3. Roof pyramid edge with randomized arb_grant backpressure
        run_core_test("RoofApex_Edge_RandBackpressure",
                      -16'sd256,  16'sd256, -16'sd256,
                       16'sd0,    16'sd384,  16'sd0,
                      12'h0F0, -16'sd3000, 16'sd5000, -16'sd2000, 1);

        // 4. Degenerate single-point 3D edge at origin with backpressure
        run_core_test("SinglePoint_Origin_RandBackpressure",
                      16'sd0, 16'sd0, 16'sd0,
                      16'sd0, 16'sd0, 16'sd0,
                      12'hFFF, 16'sd4096, -16'sd4096, 16'sd8192, 1);

        $display("PASS: tb_compute_core ALL TESTS PASSED.");
        $finish;
    end

endmodule
