`timescale 1ns / 1ps

module tb_vga_controller;

    reg         clk_vga;
    reg         rst_n;
    wire [9:0]  fb_read_x;
    wire [8:0]  fb_read_y;
    reg  [11:0] fb_pixel_in;
    wire        vga_hsync;
    wire        vga_vsync;
    wire [3:0]  vga_r;
    wire [3:0]  vga_g;
    wire [3:0]  vga_b;
    wire        video_active;
    wire        frame_tick;

    vga_controller dut (
        .clk_vga     (clk_vga),
        .rst_n       (rst_n),
        .fb_read_x   (fb_read_x),
        .fb_read_y   (fb_read_y),
        .fb_pixel_in (fb_pixel_in),
        .vga_hsync   (vga_hsync),
        .vga_vsync   (vga_vsync),
        .vga_r       (vga_r),
        .vga_g       (vga_g),
        .vga_b       (vga_b),
        .video_active(video_active),
        .frame_tick  (frame_tick)
    );

    initial begin
        clk_vga = 1'b0;
        forever #20 clk_vga = ~clk_vga; // 25 MHz pixel clock
    end

    function [11:0] synth_pixel(input [9:0] x, input [8:0] y);
        begin
            synth_pixel = {x[3:0] ^ 4'hA, y[3:0] ^ 4'h5, x[7:4] ^ y[7:4]};
        end
    endfunction

    // 1-cycle synchronous BRAM readback model
    always @(posedge clk_vga or negedge rst_n) begin
        if (!rst_n) begin
            fb_pixel_in <= 12'hFFF; // Non-zero during reset to test blanking RGB clamping
        end else begin
            fb_pixel_in <= synth_pixel(fb_read_x, fb_read_y);
        end
    end

    integer v, h;
    integer active_cnt;
    integer hsync_low_cnt;
    integer vsync_low_cnt;
    integer frame_tick_cnt;
    reg     exp_active;
    reg     exp_hsync;
    reg     exp_vsync;
    reg     exp_tick;
    reg [11:0] exp_rgb;

    initial begin
        $display("==================================================");
        $display("  TB: tb_vga_controller (800x525 = 420,000 Cycles)");
        $display("==================================================");

        rst_n = 1'b0;
        repeat (4) @(posedge clk_vga);
        #1;
        if (vga_hsync !== 1'b1 || vga_vsync !== 1'b1 || video_active !== 1'b0 ||
            vga_r !== 4'h0 || vga_g !== 4'h0 || vga_b !== 4'h0 || frame_tick !== 1'b0) begin
            $display("FAIL [Reset]: vga_hsync=%b vga_vsync=%b video_active=%b rgb=%h%h%h frame_tick=%b",
                     vga_hsync, vga_vsync, video_active, vga_r, vga_g, vga_b, frame_tick);
            $fatal(1, "tb_vga_controller reset state check failed");
        end
        $display("PASS [Test 1]: Reset state verified (hsync=1, vsync=1, video_active=0, rgb=000).");

        // Release reset on negedge clk_vga so h_cnt=0, v_cnt=0 is sampled on the next posedge clk_vga
        @(negedge clk_vga);
        rst_n = 1'b1;

        active_cnt     = 0;
        hsync_low_cnt  = 0;
        vsync_low_cnt  = 0;
        frame_tick_cnt = 0;

        for (v = 0; v < 525; v = v + 1) begin
            for (h = 0; h < 800; h = h + 1) begin
                #1;
                // Check combinational BRAM read address before posedge clk_vga
                if (h < 640) begin
                    if (fb_read_x !== h[9:0]) begin
                        $display("FAIL [fb_read_x]: at (h=%0d,v=%0d) got %0d, exp %0d", h, v, fb_read_x, h);
                        $fatal(1, "tb_vga_controller fb_read_x mismatch");
                    end
                end else begin
                    if (fb_read_x !== 10'd0) begin
                        $display("FAIL [fb_read_x blank]: at (h=%0d,v=%0d) got %0d, exp 0", h, v, fb_read_x);
                        $fatal(1, "tb_vga_controller fb_read_x blanking mismatch");
                    end
                end

                if (v < 480) begin
                    if (fb_read_y !== v[8:0]) begin
                        $display("FAIL [fb_read_y]: at (h=%0d,v=%0d) got %0d, exp %0d", h, v, fb_read_y, v);
                        $fatal(1, "tb_vga_controller fb_read_y mismatch");
                    end
                end else begin
                    if (fb_read_y !== 9'd0) begin
                        $display("FAIL [fb_read_y blank]: at (h=%0d,v=%0d) got %0d, exp 0", h, v, fb_read_y);
                        $fatal(1, "tb_vga_controller fb_read_y blanking mismatch");
                    end
                end

                // Advance posedge clk_vga: 1-cycle pipeline registers (h, v) -> outputs
                @(posedge clk_vga);
                #1;

                exp_active = (h < 640) && (v < 480);
                exp_hsync  = !((h >= 656) && (h <= 751));
                exp_vsync  = !((v >= 490) && (v <= 491));
                exp_tick   = (h == 0) && (v == 480);
                exp_rgb    = exp_active ? synth_pixel(h[9:0], v[8:0]) : 12'h000;

                if (video_active !== exp_active) begin
                    $display("FAIL [video_active]: at (h=%0d,v=%0d) got %b, exp %b", h, v, video_active, exp_active);
                    $fatal(1, "tb_vga_controller video_active mismatch");
                end
                if (vga_hsync !== exp_hsync) begin
                    $display("FAIL [vga_hsync]: at (h=%0d,v=%0d) got %b, exp %b", h, v, vga_hsync, exp_hsync);
                    $fatal(1, "tb_vga_controller vga_hsync mismatch");
                end
                if (vga_vsync !== exp_vsync) begin
                    $display("FAIL [vga_vsync]: at (h=%0d,v=%0d) got %b, exp %b", h, v, vga_vsync, exp_vsync);
                    $fatal(1, "tb_vga_controller vga_vsync mismatch");
                end
                if (frame_tick !== exp_tick) begin
                    $display("FAIL [frame_tick]: at (h=%0d,v=%0d) got %b, exp %b", h, v, frame_tick, exp_tick);
                    $fatal(1, "tb_vga_controller frame_tick mismatch");
                end
                if ({vga_r, vga_g, vga_b} !== exp_rgb) begin
                    $display("FAIL [RGB alignment/blanking]: at (h=%0d,v=%0d) active=%b got 0x%03h, exp 0x%03h",
                             h, v, video_active, {vga_r, vga_g, vga_b}, exp_rgb);
                    $fatal(1, "tb_vga_controller RGB output mismatch");
                end

                if (video_active === 1'b1) active_cnt     = active_cnt + 1;
                if (vga_hsync    === 1'b0) hsync_low_cnt  = hsync_low_cnt + 1;
                if (vga_vsync    === 1'b0) vsync_low_cnt  = vsync_low_cnt + 1;
                if (frame_tick   === 1'b1) frame_tick_cnt = frame_tick_cnt + 1;
            end
        end

        if (active_cnt !== 307200) begin
            $display("FAIL [Active Count]: got %0d, expected 307200", active_cnt);
            $fatal(1, "tb_vga_controller active pixel count mismatch");
        end
        if (hsync_low_cnt !== (525 * 96)) begin
            $display("FAIL [HSync Low Count]: got %0d, expected %0d", hsync_low_cnt, 525 * 96);
            $fatal(1, "tb_vga_controller hsync width mismatch");
        end
        if (vsync_low_cnt !== (2 * 800)) begin
            $display("FAIL [VSync Low Count]: got %0d, expected %0d", vsync_low_cnt, 2 * 800);
            $fatal(1, "tb_vga_controller vsync width mismatch");
        end
        if (frame_tick_cnt !== 1) begin
            $display("FAIL [frame_tick Count]: got %0d, expected 1", frame_tick_cnt);
            $fatal(1, "tb_vga_controller frame_tick count mismatch");
        end

        $display("PASS [Test 2]: Full 800x525=420,000 cycle sweep verified (active=307,200, hsync_low=50,400, vsync_low=1,600, frame_tick=1).");
        $display("PASS [Test 3]: 1-cycle BRAM pipeline alignment and strict blanking RGB=000 verified.");
        $display("PASS: tb_vga_controller ALL TESTS PASSED.");
        $finish;
    end

endmodule
