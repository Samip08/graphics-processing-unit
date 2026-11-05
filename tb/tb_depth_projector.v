`timescale 1ns / 1ps

module tb_depth_projector;

    reg                clk;
    reg                rst_n;
    reg                start;
    reg  signed [15:0] x_in;
    reg  signed [15:0] y_in;
    reg  signed [15:0] z_in;
    wire [9:0]         screen_x;
    wire [8:0]         screen_y;
    wire               busy;
    wire               done;

    depth_projector #(
        .SCREEN_W   (640),
        .SCREEN_H   (480),
        .CENTER_X   (320),
        .CENTER_Y   (240),
        .CAM_DIST_Q (16'sd1024),
        .MIN_Z_Q    (16'sd256),
        .FOCAL_SHIFT(9)
    ) dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .start   (start),
        .x_in    (x_in),
        .y_in    (y_in),
        .z_in    (z_in),
        .screen_x(screen_x),
        .screen_y(screen_y),
        .busy    (busy),
        .done    (done)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    task automatic run_proj_test(
        input [255:0]       label,
        input signed [15:0] xi,
        input signed [15:0] yi,
        input signed [15:0] zi,
        input [9:0]         exp_x,
        input [8:0]         exp_y
    );
        integer cyc;
        begin
            @(negedge clk);
            x_in  = xi;
            y_in  = yi;
            z_in  = zi;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            cyc = 0;
            while (done !== 1'b1 && cyc < 50) begin
                @(posedge clk);
                #1;
                cyc = cyc + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL [%0s]: Timeout waiting for done", label);
                $fatal(1, "tb_depth_projector timeout");
            end
            if (busy !== 1'b0) begin
                $display("FAIL [%0s]: busy not 0 on done", label);
                $fatal(1, "tb_depth_projector busy handshake error");
            end
            if (screen_x !== exp_x || screen_y !== exp_y) begin
                $display("FAIL [%0s]: in=(%0d,%0d,%0d) -> got (%0d,%0d), expected (%0d,%0d)",
                         label, xi, yi, zi, screen_x, screen_y, exp_x, exp_y);
                $fatal(1, "tb_depth_projector coordinate mismatch");
            end

            $display("PASS [%0s]: (%0d,%0d,%0d) -> (%0d,%0d) in %0d cycles",
                     label, xi, yi, zi, screen_x, screen_y, cyc);

            @(posedge clk);
            #1;
            if (done !== 1'b0) begin
                $display("FAIL [%0s]: done stayed high >1 cycle", label);
                $fatal(1, "tb_depth_projector multi-cycle done");
            end
        end
    endtask

    initial begin
        $display("==================================================");
        $display("  TB: tb_depth_projector                          ");
        $display("==================================================");

        rst_n = 1'b0;
        start = 1'b0;
        x_in  = 16'sd0;
        y_in  = 16'sd0;
        z_in  = 16'sd0;

        repeat (4) @(posedge clk);
        #1;
        if (busy !== 1'b0 || done !== 1'b0) begin
            $display("FAIL [Reset]: busy=%b done=%b", busy, done);
            $fatal(1, "tb_depth_projector reset check failed");
        end
        @(negedge clk);
        rst_n = 1'b1;

        // 1. Exact center (0,0,0) -> (320, 240)
        run_proj_test("Center_Origin",         16'sd0,      16'sd0,      16'sd0,     10'd320, 9'd240);

        // 2. Unit points (±256, ±256, 0) -> (448/192, 112/368)
        run_proj_test("Unit_PP_z0",            16'sd256,    16'sd256,    16'sd0,     10'd448, 9'd112);
        run_proj_test("Unit_NN_z0",           -16'sd256,   -16'sd256,    16'sd0,     10'd192, 9'd368);
        run_proj_test("Unit_PN_z0",            16'sd256,   -16'sd256,    16'sd0,     10'd448, 9'd368);
        run_proj_test("Unit_NP_z0",           -16'sd256,    16'sd256,    16'sd0,     10'd192, 9'd112);

        // 3. Far depth z > 0 (z_in = +1024 -> z_eff = 2048)
        run_proj_test("FarDepth_z1024_PP",     16'sd256,    16'sd256,    16'sd1024,  10'd384, 9'd176);
        run_proj_test("FarDepth_z1024_NP",    -16'sd512,    16'sd512,    16'sd1024,  10'd192, 9'd112);

        // 4. Near-plane clamp z_in = -1024 -> z_eff = 256 (and z_in = -2048 -> z_eff = 256)
        run_proj_test("NearClamp_z_m1024",     16'sd64,     16'sd64,    -16'sd1024,  10'd448, 9'd112);
        run_proj_test("NearClamp_z_m2048",    -16'sd128,   -16'sd64,    -16'sd2048,  10'd64,  9'd368);

        // 5. Off-screen saturation clamping to [0..639] and [0..479]
        run_proj_test("SatClamp_MaxRightTop",  16'sd512,    16'sd512,   -16'sd1024,  10'd639, 9'd0);
        run_proj_test("SatClamp_MaxLeftBot",  -16'sd512,   -16'sd512,   -16'sd1024,  10'd0,   9'd479);
        run_proj_test("SatClamp_HugeCoords1",  16'sd16384, -16'sd16384,  16'sd0,     10'd639, 9'd479);
        run_proj_test("SatClamp_HugeCoords2", -16'sd16384,  16'sd16384,  16'sd0,     10'd0,   9'd0);
        // 6. Extreme most-negative Q8.8 coordinate (-16'sd32768, -16'sd32768, 0) -> (0, 479) (LOW-1)
        run_proj_test("SatClamp_MinInt_m32768",-16'sd32768, -16'sd32768,  16'sd0,     10'd0,   9'd479);

        $display("PASS: tb_depth_projector ALL TESTS PASSED.");
        $finish;
    end

endmodule
