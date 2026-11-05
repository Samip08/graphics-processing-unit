`timescale 1ns / 1ps

module tb_clock_gen;

    reg  clk_sys;
    reg  rst_n;
    reg  vga_vsync_async;

    wire clk_vga_div2;
    wire pix_stb_div2;
    wire vsync_rising_div2;

    wire clk_vga_div4;
    wire pix_stb_div4;
    wire vsync_rising_div4;

    clock_gen #(
        .DIV_FACTOR(2)
    ) dut_div2 (
        .clk_sys         (clk_sys),
        .rst_n           (rst_n),
        .vga_vsync_async (vga_vsync_async),
        .clk_vga         (clk_vga_div2),
        .pix_stb         (pix_stb_div2),
        .vsync_rising_sys(vsync_rising_div2)
    );

    clock_gen #(
        .DIV_FACTOR(4)
    ) dut_div4 (
        .clk_sys         (clk_sys),
        .rst_n           (rst_n),
        .vga_vsync_async (vga_vsync_async),
        .clk_vga         (clk_vga_div4),
        .pix_stb         (pix_stb_div4),
        .vsync_rising_sys(vsync_rising_div4)
    );

    initial begin
        clk_sys = 1'b0;
        forever #10 clk_sys = ~clk_sys; // 50 MHz system clock
    end

    integer i;
    integer high_cnt_div2, stb_cnt_div2, prev_stb_div2;
    integer high_cnt_div4, stb_cnt_div4, prev_stb_div4;
    integer vsync_pulse_cnt_div2, vsync_pulse_cnt_div4;
    integer vsync_rise_latency;

    initial begin
        $display("==================================================");
        $display("  TB: tb_clock_gen (DIV_FACTOR=2, DIV_FACTOR=4)   ");
        $display("==================================================");

        rst_n = 1'b0;
        vga_vsync_async = 1'b0;
        high_cnt_div2 = 0;
        stb_cnt_div2  = 0;
        prev_stb_div2 = 0;
        high_cnt_div4 = 0;
        stb_cnt_div4  = 0;
        prev_stb_div4 = 0;

        repeat (4) @(posedge clk_sys);
        #1;
        // Check reset state
        if (clk_vga_div2 !== 1'b0 || pix_stb_div2 !== 1'b0 || vsync_rising_div2 !== 1'b0 ||
            clk_vga_div4 !== 1'b0 || pix_stb_div4 !== 1'b0 || vsync_rising_div4 !== 1'b0) begin
            $display("FAIL [Reset Check]: Outputs not zero during active-low reset.");
            $fatal(1, "tb_clock_gen failed reset check");
        end
        $display("PASS [Test 1]: Reset state verified for DIV_FACTOR=2 and DIV_FACTOR=4.");

        // Release reset aligned prior to posedge
        @(negedge clk_sys);
        rst_n = 1'b1;

        // Measure 100 clk_sys cycles for duty cycle and single-cycle pix_stb
        for (i = 0; i < 100; i = i + 1) begin
            @(posedge clk_sys);
            #1;
            if (clk_vga_div2 === 1'b1) high_cnt_div2 = high_cnt_div2 + 1;
            if (pix_stb_div2 === 1'b1) begin
                stb_cnt_div2 = stb_cnt_div2 + 1;
                if (prev_stb_div2 == 1) begin
                    $display("FAIL [DIV2 pix_stb]: Consecutive high cycles detected at cycle %0d", i);
                    $fatal(1, "tb_clock_gen DIV2 pix_stb not single-cycle");
                end
            end
            prev_stb_div2 = (pix_stb_div2 === 1'b1) ? 1 : 0;

            if (clk_vga_div4 === 1'b1) high_cnt_div4 = high_cnt_div4 + 1;
            if (pix_stb_div4 === 1'b1) begin
                stb_cnt_div4 = stb_cnt_div4 + 1;
                if (prev_stb_div4 == 1) begin
                    $display("FAIL [DIV4 pix_stb]: Consecutive high cycles detected at cycle %0d", i);
                    $fatal(1, "tb_clock_gen DIV4 pix_stb not single-cycle");
                end
            end
            prev_stb_div4 = (pix_stb_div4 === 1'b1) ? 1 : 0;
        end

        if (high_cnt_div2 !== 50 || stb_cnt_div2 !== 50) begin
            $display("FAIL [DIV_FACTOR=2]: high_cnt=%0d (exp 50), stb_cnt=%0d (exp 50)",
                     high_cnt_div2, stb_cnt_div2);
            $fatal(1, "tb_clock_gen DIV_FACTOR=2 duty/strobe count mismatch");
        end
        $display("PASS [Test 2]: DIV_FACTOR=2 duty cycle (50/100) and single-cycle pix_stb (50/100) verified.");

        if (high_cnt_div4 !== 50 || stb_cnt_div4 !== 25) begin
            $display("FAIL [DIV_FACTOR=4]: high_cnt=%0d (exp 50), stb_cnt=%0d (exp 25)",
                     high_cnt_div4, stb_cnt_div4);
            $fatal(1, "tb_clock_gen DIV_FACTOR=4 duty/strobe count mismatch");
        end
        $display("PASS [Test 3]: DIV_FACTOR=4 duty cycle (50/100) and single-cycle pix_stb (25/100) verified.");

        // Test 4: 3-FF CDC vsync_rising_sys edge detection
        @(negedge clk_sys);
        vga_vsync_async = 1'b1; // 0 -> 1 rising edge
        vsync_pulse_cnt_div2 = 0;
        vsync_pulse_cnt_div4 = 0;
        vsync_rise_latency   = -1;

        for (i = 1; i <= 10; i = i + 1) begin
            @(posedge clk_sys);
            #1;
            if (vsync_rising_div2 === 1'b1) begin
                vsync_pulse_cnt_div2 = vsync_pulse_cnt_div2 + 1;
                vsync_rise_latency   = i;
            end
            if (vsync_rising_div4 === 1'b1) begin
                vsync_pulse_cnt_div4 = vsync_pulse_cnt_div4 + 1;
            end
        end

        if (vsync_pulse_cnt_div2 !== 1 || vsync_pulse_cnt_div4 !== 1 || vsync_rise_latency !== 3) begin
            $display("FAIL [CDC Rising Edge]: pulse_cnt_div2=%0d, pulse_cnt_div4=%0d, latency=%0d (exp 3 cycles)",
                     vsync_pulse_cnt_div2, vsync_pulse_cnt_div4, vsync_rise_latency);
            $fatal(1, "tb_clock_gen 3-FF vsync_rising_sys rising edge check failed");
        end

        // Falling edge 1 -> 0 should NOT produce a pulse
        @(negedge clk_sys);
        vga_vsync_async = 1'b0;
        vsync_pulse_cnt_div2 = 0;
        for (i = 1; i <= 8; i = i + 1) begin
            @(posedge clk_sys);
            #1;
            if (vsync_rising_div2 === 1'b1) vsync_pulse_cnt_div2 = vsync_pulse_cnt_div2 + 1;
        end
        if (vsync_pulse_cnt_div2 !== 0) begin
            $display("FAIL [CDC Falling Edge]: Spurious vsync_rising_sys pulse on 1->0 transition");
            $fatal(1, "tb_clock_gen spurious pulse on falling edge");
        end

        // Second rising edge 0 -> 1
        @(negedge clk_sys);
        vga_vsync_async = 1'b1;
        vsync_pulse_cnt_div2 = 0;
        for (i = 1; i <= 8; i = i + 1) begin
            @(posedge clk_sys);
            #1;
            if (vsync_rising_div2 === 1'b1) vsync_pulse_cnt_div2 = vsync_pulse_cnt_div2 + 1;
        end
        if (vsync_pulse_cnt_div2 !== 1) begin
            $display("FAIL [CDC Second Rising Edge]: Expected 1 pulse, got %0d", vsync_pulse_cnt_div2);
            $fatal(1, "tb_clock_gen second rising edge failed");
        end

        $display("PASS [Test 4]: 3-FF CDC vsync_rising_sys single-cycle pulse & latency=3 verified.");
        $display("PASS: tb_clock_gen ALL TESTS PASSED.");
        $finish;
    end

endmodule
