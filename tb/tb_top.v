`timescale 1ns / 1ps

module tb_top;

    localparam COLOR_W       = 12;
    localparam CORDIC_STAGES = 12;
    localparam CLK_DIV       = 2;
    localparam BANK_DEPTH    = 76800;

    reg        clk;
    reg        rst_n;
    reg  [5:0] btn_rot;
    reg        btn_render;
    reg        sw_auto_rot;
    reg        sw_model_sel;
    reg        sw_clear_en;

    // 4-Core DUT outputs
    wire       vga_hsync_4c;
    wire       vga_vsync_4c;
    wire [3:0] vga_r_4c;
    wire [3:0] vga_g_4c;
    wire [3:0] vga_b_4c;
    wire       vga_video_active_4c;
    wire       frame_busy_4c;
    wire       frame_done_4c;
    wire [3:0] cores_active_led_4c;

    // 8-Core DUT outputs
    wire       vga_hsync_8c;
    wire       vga_vsync_8c;
    wire [3:0] vga_r_8c;
    wire [3:0] vga_g_8c;
    wire [3:0] vga_b_8c;
    wire       vga_video_active_8c;
    wire       frame_busy_8c;
    wire       frame_done_8c;
    wire [7:0] cores_active_led_8c;

    top #(
        .NUM_CORES    (4),
        .COLOR_W      (COLOR_W),
        .CORDIC_STAGES(CORDIC_STAGES),
        .CLK_DIV      (CLK_DIV),
        .BANK_DEPTH   (BANK_DEPTH),
        .INIT_ANGLE_X (16'sd2048),
        .INIT_ANGLE_Y (16'sd4096),
        .INIT_ANGLE_Z (16'sd1024)
    ) dut_4c (
        .clk             (clk),
        .rst_n           (rst_n),
        .btn_rot         (btn_rot),
        .btn_render      (btn_render),
        .sw_auto_rot     (sw_auto_rot),
        .sw_model_sel    (sw_model_sel),
        .sw_clear_en     (sw_clear_en),
        .vga_hsync       (vga_hsync_4c),
        .vga_vsync       (vga_vsync_4c),
        .vga_r           (vga_r_4c),
        .vga_g           (vga_g_4c),
        .vga_b           (vga_b_4c),
        .vga_video_active(vga_video_active_4c),
        .frame_busy      (frame_busy_4c),
        .frame_done      (frame_done_4c),
        .cores_active_led(cores_active_led_4c)
    );

    top #(
        .NUM_CORES    (8),
        .COLOR_W      (COLOR_W),
        .CORDIC_STAGES(CORDIC_STAGES),
        .CLK_DIV      (CLK_DIV),
        .BANK_DEPTH   (BANK_DEPTH),
        .INIT_ANGLE_X (16'sd2048),
        .INIT_ANGLE_Y (16'sd4096),
        .INIT_ANGLE_Z (16'sd1024)
    ) dut_8c (
        .clk             (clk),
        .rst_n           (rst_n),
        .btn_rot         (btn_rot),
        .btn_render      (btn_render),
        .sw_auto_rot     (sw_auto_rot),
        .sw_model_sel    (sw_model_sel),
        .sw_clear_en     (sw_clear_en),
        .vga_hsync       (vga_hsync_8c),
        .vga_vsync       (vga_vsync_8c),
        .vga_r           (vga_r_8c),
        .vga_g           (vga_g_8c),
        .vga_b           (vga_b_8c),
        .vga_video_active(vga_video_active_8c),
        .frame_busy      (frame_busy_8c),
        .frame_done      (frame_done_8c),
        .cores_active_led(cores_active_led_8c)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk; // 50 MHz system clock
    end

    // Captured 640x480 framebuffers read from the 4 BRAM banks via Port-B VGA scanout
    reg [11:0] fb_capture_4c [0:307199];
    reg [11:0] fb_capture_8c [0:307199];

    integer cycles_4c;
    integer cycles_8c;
    integer writes_4c;
    integer writes_8c;

    // Trigger a render on both 4-core and 8-core DUTs and measure cycle counts to frame_done
    task automatic render_both_and_measure(
        input [255:0] label,
        input         model_bit,
        input         clear_bit,
        input [5:0]   rot_bits
    );
        reg done_seen_4c;
        reg done_seen_8c;
        integer cyc;
        begin
            @(negedge clk);
            sw_model_sel = model_bit;
            sw_clear_en  = clear_bit;
            btn_rot      = rot_bits;
            btn_render   = 1'b1;
            @(negedge clk);
            btn_render   = 1'b0;
            btn_rot      = 6'b000000;

            done_seen_4c = 1'b0;
            done_seen_8c = 1'b0;
            cycles_4c    = 0;
            cycles_8c    = 0;
            cyc          = 0;

            while ((!done_seen_4c || !done_seen_8c) && cyc < 300000) begin
                @(posedge clk);
                #1;
                cyc = cyc + 1;
                if (!done_seen_4c) begin
                    if (frame_done_4c === 1'b1) begin
                        done_seen_4c = 1'b1;
                        cycles_4c    = cyc;
                    end
                end
                if (!done_seen_8c) begin
                    if (frame_done_8c === 1'b1) begin
                        done_seen_8c = 1'b1;
                        cycles_8c    = cyc;
                    end
                end
            end

            if (!done_seen_4c || !done_seen_8c) begin
                $display("FAIL [%0s]: Timeout waiting for frame_done (done_4c=%b, done_8c=%b)",
                         label, done_seen_4c, done_seen_8c);
                $fatal(1, "tb_top render timeout");
            end
            if (frame_busy_4c !== 1'b0 || frame_busy_8c !== 1'b0 ||
                cores_active_led_4c !== 4'h0 || cores_active_led_8c !== 8'h00) begin
                $display("FAIL [%0s]: Busy or LED signals still active after both frames completed", label);
                $fatal(1, "tb_top post-render busy check failed");
            end
            if (!(cycles_8c < cycles_4c)) begin
                $display("FAIL [%0s]: Expected cycles_8c (%0d) < cycles_4c (%0d)",
                         label, cycles_8c, cycles_4c);
                $fatal(1, "tb_top 8-core speedup check failed");
            end
            $display("PASS [%0s Render]: cycles_4c=%0d, cycles_8c=%0d (cycles_8c < cycles_4c verified).",
                     label, cycles_4c, cycles_8c);
        end
    endtask

    // Read all 4 BRAM banks (640x480 = 307,200 pixels) via Port-B synchronous VGA readout
    task automatic capture_and_compare_portb(
        input [255:0] label
    );
        integer line_y;
        integer sub_clk;
        integer px;
        integer idx;
        integer geom_mismatches;
        integer vertex_overlap_diffs;
        begin
            // Synchronize to VSync pulse (lines 490..491) so we capture from line 0, pixel 0
            while (vga_vsync_4c !== 1'b0) @(posedge clk);
            while (vga_vsync_4c !== 1'b1) @(posedge clk);

            for (line_y = 0; line_y < 480; line_y = line_y + 1) begin
                // Wait for rising edge of vga_video_active at the start of active scanline line_y
                while (vga_video_active_4c !== 1'b1) begin
                    @(posedge clk);
                    #1;
                end

                // Sample all 640 pixels across the active scanline (1 pixel per CLK_DIV clk cycles)
                for (sub_clk = 0; sub_clk < (640 * CLK_DIV); sub_clk = sub_clk + 1) begin
                    if (vga_video_active_4c !== 1'b1 || vga_video_active_8c !== 1'b1) begin
                        $display("FAIL [%0s]: vga_video_active dropped prematurely at y=%0d sub_clk=%0d",
                                 label, line_y, sub_clk);
                        $fatal(1, "tb_top vga_video_active width error");
                    end
                    if ((sub_clk % CLK_DIV) == 0) begin
                        px  = sub_clk / CLK_DIV;
                        idx = line_y * 640 + px;
                        fb_capture_4c[idx] = {vga_r_4c, vga_g_4c, vga_b_4c};
                        fb_capture_8c[idx] = {vga_r_8c, vga_g_8c, vga_b_8c};
                    end
                    @(posedge clk);
                    #1;
                end
            end

            writes_4c  = 0;
            writes_8c  = 0;
            geom_mismatches      = 0;
            vertex_overlap_diffs = 0;

            for (idx = 0; idx < 307200; idx = idx + 1) begin
                if (fb_capture_4c[idx] !== 12'h000) writes_4c = writes_4c + 1;
                if (fb_capture_8c[idx] !== 12'h000) writes_8c = writes_8c + 1;
                if ((fb_capture_4c[idx] !== 12'h000) !== (fb_capture_8c[idx] !== 12'h000)) begin
                    if (geom_mismatches < 5) begin
                        $display("FAIL [%0s]: Wireframe geometry mismatch at pixel %0d (x=%0d, y=%0d): 4c=0x%03h vs 8c=0x%03h",
                                 label, idx, idx % 640, idx / 640, fb_capture_4c[idx], fb_capture_8c[idx]);
                    end
                    geom_mismatches = geom_mismatches + 1;
                end else if (fb_capture_4c[idx] !== fb_capture_8c[idx]) begin
                    vertex_overlap_diffs = vertex_overlap_diffs + 1;
                end
            end

            if (writes_4c == 0 || writes_8c == 0) begin
                $display("FAIL [%0s]: Blank framebuffer! writes_4c=%0d writes_8c=%0d", label, writes_4c, writes_8c);
                $fatal(1, "tb_top zero pixels rendered");
            end
            if (writes_4c !== writes_8c || geom_mismatches !== 0 || vertex_overlap_diffs > 32) begin
                $display("FAIL [%0s]: writes_4c=%0d, writes_8c=%0d, geom_mismatches=%0d, vertex_overlap_diffs=%0d",
                         label, writes_4c, writes_8c, geom_mismatches, vertex_overlap_diffs);
                $fatal(1, "tb_top 4-core vs 8-core framebuffer equivalence check failed");
            end

            $display("PASS [%0s Equivalence]: writes_4c=%0d == writes_8c=%0d, 0/307,200 geometry mismatches (%0d shared-vertex last-writer-wins pixels).",
                     label, writes_4c, writes_8c, vertex_overlap_diffs);
        end
    endtask

    task automatic dump_ppm_4c(input [8*64-1:0] filename);
        integer fd, idx;
        reg [11:0] pix;
        integer r8, g8, b8;
        begin
            fd = $fopen(filename, "w");
            if (fd == 0) begin
                $display("FAIL [PPM Dump]: Could not open %0s for writing", filename);
                $fatal(1, "tb_top fopen failed");
            end
            $fwrite(fd, "P3\n640 480\n255\n");
            for (idx = 0; idx < 307200; idx = idx + 1) begin
                pix = fb_capture_4c[idx];
                r8  = {pix[11:8], pix[11:8]};
                g8  = {pix[7:4],  pix[7:4]};
                b8  = {pix[3:0],  pix[3:0]};
                $fwrite(fd, "%0d %0d %0d\n", r8, g8, b8);
            end
            $fclose(fd);
            $display("PASS [PPM Dump]: Wrote 640x480 frame to %0s", filename);
        end
    endtask

    task automatic dump_ppm_8c(input [8*64-1:0] filename);
        integer fd, idx;
        reg [11:0] pix;
        integer r8, g8, b8;
        begin
            fd = $fopen(filename, "w");
            if (fd == 0) begin
                $display("FAIL [PPM Dump]: Could not open %0s for writing", filename);
                $fatal(1, "tb_top fopen failed");
            end
            $fwrite(fd, "P3\n640 480\n255\n");
            for (idx = 0; idx < 307200; idx = idx + 1) begin
                pix = fb_capture_8c[idx];
                r8  = {pix[11:8], pix[11:8]};
                g8  = {pix[7:4],  pix[7:4]};
                b8  = {pix[3:0],  pix[3:0]};
                $fwrite(fd, "%0d %0d %0d\n", r8, g8, b8);
            end
            $fclose(fd);
            $display("PASS [PPM Dump]: Wrote 640x480 frame to %0s", filename);
        end
    endtask

    initial begin
        $display("==================================================");
        $display("  TB: tb_top (4-Core vs 8-Core Full System Test)  ");
        $display("==================================================");

        rst_n        = 1'b0;
        btn_rot      = 6'b000000;
        btn_render   = 1'b0;
        sw_auto_rot  = 1'b0;
        sw_model_sel = 1'b0;
        sw_clear_en  = 1'b0;

        repeat (6) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // 1. Render Model 0 (16-Edge Cube + Roof Pyramid) on 4-core and 8-core
        render_both_and_measure("Model0_CubePyramid", 1'b0, 1'b0, 6'b000000);
        capture_and_compare_portb("Model0_CubePyramid");
        dump_ppm_4c(".arkenos/frame_model0_4core.ppm");
        dump_ppm_8c(".arkenos/frame_model0_8core.ppm");

        // 2. Render Model 1 (24-Edge Octahedron + Inner Cube) with hardware clear enabled (sw_clear_en=1)
        render_both_and_measure("Model1_OctahedronCube", 1'b1, 1'b1, 6'b000101);
        capture_and_compare_portb("Model1_OctahedronCube");
        dump_ppm_8c(".arkenos/frame_model1_8core.ppm");

        $display("PASS: tb_top ALL SYSTEM TESTS & PPM DUMPS PASSED.");
        $finish;
    end

endmodule
