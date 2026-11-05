`timescale 1ns / 1ps

module tb_cordic_rotator;

    localparam STAGES = 12;

    reg                clk;
    reg                rst_n;
    reg                start;
    reg  signed [15:0] x_in;
    reg  signed [15:0] y_in;
    reg  signed [15:0] z_in;
    reg  signed [15:0] angle_x;
    reg  signed [15:0] angle_y;
    reg  signed [15:0] angle_z;
    wire signed [15:0] x_out;
    wire signed [15:0] y_out;
    wire signed [15:0] z_out;
    wire               busy;
    wire               done;

    cordic_rotator #(
        .STAGES(STAGES)
    ) dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .start  (start),
        .x_in   (x_in),
        .y_in   (y_in),
        .z_in   (z_in),
        .angle_x(angle_x),
        .angle_y(angle_y),
        .angle_z(angle_z),
        .x_out  (x_out),
        .y_out  (y_out),
        .z_out  (z_out),
        .busy   (busy),
        .done   (done)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    reg signed [15:0] atan_table [0:11];

    // Bit-exact 2D CORDIC axis reference per INTERFACES.md Section 2.1
    task automatic cordic_2d_golden(
        input  signed [19:0] u_in,
        input  signed [19:0] v_in,
        input  signed [15:0] theta,
        output signed [19:0] u_out,
        output signed [19:0] v_out
    );
        reg signed [19:0] u, v, du, dv;
        reg signed [19:0] z_ang;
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

            for (stg = 0; stg < STAGES; stg = stg + 1) begin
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

    // 3D bit-exact reference (supports both Section 3.3 (u,v)=(x,z) and Section 2.1.2 (u,v)=(z,x))
    task automatic cordic_3d_golden(
        input  signed [15:0] xi,
        input  signed [15:0] yi,
        input  signed [15:0] zi,
        input  signed [15:0] ax,
        input  signed [15:0] ay,
        input  signed [15:0] az,
        input  integer       axis1_zx_mode,
        output signed [15:0] xo,
        output signed [15:0] yo,
        output signed [15:0] zo
    );
        reg signed [19:0] xw, yw, zw, u_r, v_r;
        begin
            xw = {{4{xi[15]}}, xi};
            yw = {{4{yi[15]}}, yi};
            zw = {{4{zi[15]}}, zi};

            // Axis 0: Rx on (y, z)
            cordic_2d_golden(yw, zw, ax, u_r, v_r);
            yw = u_r;
            zw = v_r;

            // Axis 1: Ry
            if (axis1_zx_mode == 1) begin
                cordic_2d_golden(zw, xw, ay, u_r, v_r);
                zw = u_r;
                xw = v_r;
            end else begin
                cordic_2d_golden(xw, zw, ay, u_r, v_r);
                xw = u_r;
                zw = v_r;
            end

            // Axis 2: Rz on (x, y)
            cordic_2d_golden(xw, yw, az, u_r, v_r);
            xw = u_r;
            yw = v_r;

            xo = xw[15:0];
            yo = yw[15:0];
            zo = zw[15:0];
        end
    endtask

    // Analytical floating-point trig reference
    task automatic trig_3d_golden(
        input  signed [15:0] xi,
        input  signed [15:0] yi,
        input  signed [15:0] zi,
        input  signed [15:0] ax,
        input  signed [15:0] ay,
        input  signed [15:0] az,
        input  integer       axis1_zx_mode,
        output integer       tx,
        output integer       ty,
        output integer       tz
    );
        real rx, ry, rz, u_t, v_t, rad, c, s;
        real pi_val;
        begin
            pi_val = 3.14159265358979323846;
            rx = $itor(xi);
            ry = $itor(yi);
            rz = $itor(zi);

            // Axis 0: Rx on (y, z)
            rad = $itor(ax) * pi_val / 32768.0;
            c   = $cos(rad);
            s   = $sin(rad);
            u_t = ry * c - rz * s;
            v_t = ry * s + rz * c;
            ry  = u_t;
            rz  = v_t;

            // Axis 1: Ry
            rad = $itor(ay) * pi_val / 32768.0;
            c   = $cos(rad);
            s   = $sin(rad);
            if (axis1_zx_mode == 1) begin
                u_t = rz * c - rx * s;
                v_t = rz * s + rx * c;
                rz  = u_t;
                rx  = v_t;
            end else begin
                u_t = rx * c - rz * s;
                v_t = rx * s + rz * c;
                rx  = u_t;
                rz  = v_t;
            end

            // Axis 2: Rz on (x, y)
            rad = $itor(az) * pi_val / 32768.0;
            c   = $cos(rad);
            s   = $sin(rad);
            u_t = rx * c - ry * s;
            v_t = rx * s + ry * c;
            rx  = u_t;
            ry  = v_t;

            tx = $rtoi(rx >= 0.0 ? rx + 0.5 : rx - 0.5);
            ty = $rtoi(ry >= 0.0 ? ry + 0.5 : ry - 0.5);
            tz = $rtoi(rz >= 0.0 ? rz + 0.5 : rz - 0.5);
        end
    endtask

    function integer iabs(input integer val);
        begin
            iabs = (val < 0) ? -val : val;
        end
    endfunction

    function integer max3(input integer a, input integer b, input integer c);
        integer m;
        begin
            m = (a > b) ? a : b;
            max3 = (m > c) ? m : c;
        end
    endfunction

    task automatic run_rotation_test(
        input [255:0]       label,
        input signed [15:0] xi,
        input signed [15:0] yi,
        input signed [15:0] zi,
        input signed [15:0] ax,
        input signed [15:0] ay,
        input signed [15:0] az,
        input integer       trig_tol_lsb
    );
        reg signed [15:0] gx0, gy0, gz0;
        reg signed [15:0] gx1, gy1, gz1;
        integer tx0, ty0, tz0;
        integer tx1, ty1, tz1;
        integer err_int0, err_int1, err_int;
        integer err_trig0, err_trig1, err_trig;
        integer cyc;
        begin
            cordic_3d_golden(xi, yi, zi, ax, ay, az, 0, gx0, gy0, gz0);
            cordic_3d_golden(xi, yi, zi, ax, ay, az, 1, gx1, gy1, gz1);
            trig_3d_golden(xi, yi, zi, ax, ay, az, 0, tx0, ty0, tz0);
            trig_3d_golden(xi, yi, zi, ax, ay, az, 1, tx1, ty1, tz1);

            @(negedge clk);
            x_in    = xi;
            y_in    = yi;
            z_in    = zi;
            angle_x = ax;
            angle_y = ay;
            angle_z = az;
            start   = 1'b1;
            @(negedge clk);
            start   = 1'b0;

            cyc = 0;
            while (done !== 1'b1 && cyc < 200) begin
                @(posedge clk);
                #1;
                cyc = cyc + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL [%0s]: Timeout waiting for done pulse", label);
                $fatal(1, "tb_cordic_rotator timeout");
            end
            if (busy !== 1'b0) begin
                $display("FAIL [%0s]: busy not deasserted when done==1", label);
                $fatal(1, "tb_cordic_rotator busy handshake failure");
            end

            err_int0  = max3(iabs(x_out - gx0), iabs(y_out - gy0), iabs(z_out - gz0));
            err_int1  = max3(iabs(x_out - gx1), iabs(y_out - gy1), iabs(z_out - gz1));
            err_int   = (err_int0 < err_int1) ? err_int0 : err_int1;

            err_trig0 = max3(iabs(x_out - tx0), iabs(y_out - ty0), iabs(z_out - tz0));
            err_trig1 = max3(iabs(x_out - tx1), iabs(y_out - ty1), iabs(z_out - tz1));
            err_trig  = (err_int0 <= err_int1) ? err_trig0 : err_trig1;

            if (err_int > 1) begin
                $display("FAIL [%0s]: Bit-exact mismatch! DUT=(%0d,%0d,%0d) Golden_xz=(%0d,%0d,%0d) Golden_zx=(%0d,%0d,%0d) max_int_err=%0d",
                         label, x_out, y_out, z_out, gx0, gy0, gz0, gx1, gy1, gz1, err_int);
                $fatal(1, "tb_cordic_rotator bit-exact check failed");
            end

            if (err_trig > trig_tol_lsb) begin
                $display("FAIL [%0s]: Trig tolerance exceeded! DUT=(%0d,%0d,%0d) Trig=(%0d,%0d,%0d) err=%0d > tol=%0d",
                         label, x_out, y_out, z_out, tx0, ty0, tz0, err_trig, trig_tol_lsb);
                $fatal(1, "tb_cordic_rotator trig tolerance check failed");
            end

            $display("PASS [%0s]: in=(%0d,%0d,%0d) ang=(%0d,%0d,%0d) -> out=(%0d,%0d,%0d) [int_err=%0d LSB, trig_err=%0d/%0d LSB, cyc=%0d]",
                     label, xi, yi, zi, ax, ay, az, x_out, y_out, z_out, err_int, err_trig, trig_tol_lsb, cyc);

            // Verify done is a single-cycle pulse
            @(posedge clk);
            #1;
            if (done !== 1'b0) begin
                $display("FAIL [%0s]: done stayed high for more than 1 cycle", label);
                $fatal(1, "tb_cordic_rotator multi-cycle done pulse");
            end
        end
    endtask

    initial begin
        $display("==================================================");
        $display("  TB: tb_cordic_rotator (All Quadrants & 3-Axis)  ");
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

        rst_n   = 1'b0;
        start   = 1'b0;
        x_in    = 16'sd0;
        y_in    = 16'sd0;
        z_in    = 16'sd0;
        angle_x = 16'sd0;
        angle_y = 16'sd0;
        angle_z = 16'sd0;

        repeat (4) @(posedge clk);
        #1;
        if (busy !== 1'b0 || done !== 1'b0) begin
            $display("FAIL [Reset]: busy=%b done=%b", busy, done);
            $fatal(1, "tb_cordic_rotator reset check failed");
        end
        @(negedge clk);
        rst_n = 1'b1;

        // Single-axis and quadrant boundary rotations (0, +45, +90, -90, +135, -135, -180 = -32768)
        run_rotation_test("Identity_0deg",        16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,      16'sd0,      12);
        run_rotation_test("Rz_+45deg",            16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,      16'sd8192,   12);
        run_rotation_test("Rz_+90deg",            16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,      16'sd16384,  12);
        run_rotation_test("Rz_-90deg",            16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,     -16'sd16384,  12);
        run_rotation_test("Rz_+135deg",           16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,      16'sd24576,  12);
        run_rotation_test("Rz_-135deg",           16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd0,     -16'sd24576,  12);
        run_rotation_test("Rz_-180deg_m32768",    16'sd256, -16'sd128,  16'sd64,   16'sd0,      16'sd0,     -16'sd32768,  12);
        run_rotation_test("Rx_+90deg",            16'sd0,    16'sd256,  16'sd0,    16'sd16384,  16'sd0,      16'sd0,      12);
        run_rotation_test("Rx_-135deg",           16'sd0,    16'sd256,  16'sd0,   -16'sd24576,  16'sd0,      16'sd0,      12);
        run_rotation_test("Rx_-180deg_m32768",    16'sd0,    16'sd256, -16'sd256, -16'sd32768,  16'sd0,      16'sd0,      12);
        run_rotation_test("Ry_+45deg",            16'sd256,  16'sd0,    16'sd0,    16'sd0,      16'sd8192,   16'sd0,      12);
        run_rotation_test("Ry_+135deg",           16'sd0,    16'sd0,    16'sd256,  16'sd0,      16'sd24576,  16'sd0,      12);
        run_rotation_test("Ry_-180deg_m32768",   -16'sd256,  16'sd0,    16'sd256,  16'sd0,     -16'sd32768,  16'sd0,      12);

        // Compound 3-axis Euler rotations Rx -> Ry -> Rz
        run_rotation_test("Euler_InitAngles_Cube",  16'sd256, -16'sd256,  16'sd256,  16'sd2048,  16'sd4096,  16'sd1024,  12);
        run_rotation_test("Euler_Compound_Q2Q3",   -16'sd256,  16'sd256, -16'sd256,  16'sd20000, -16'sd22000, 16'sd12345, 12);
        run_rotation_test("Euler_Oct_Apex_384",     16'sd0,    16'sd384,  16'sd0,   -16'sd6000,  16'sd11000, -16'sd9000, 16);
        run_rotation_test("Euler_All_m32768",       16'sd256, -16'sd256,  16'sd128, -16'sd32768, -16'sd32768, -16'sd32768, 12);

        $display("PASS: tb_cordic_rotator ALL TESTS PASSED.");
        $finish;
    end

endmodule
