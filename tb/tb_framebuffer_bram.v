`timescale 1ns / 1ps

module tb_framebuffer_bram;

    localparam COLOR_W    = 12;
    localparam BANK_DEPTH = 76800;

    reg                  clk_sys;
    reg                  clk_vga;
    reg                  clear_we;
    reg  [16:0]          clear_addr;
    reg  [3:0]           bank_we;
    reg  [4*17-1:0]      bank_waddr;
    reg  [4*COLOR_W-1:0] bank_wdata;
    reg  [9:0]           vga_x;
    reg  [8:0]           vga_y;
    wire [COLOR_W-1:0]   vga_pixel_data;

    framebuffer_bram #(
        .COLOR_W   (COLOR_W),
        .BANK_DEPTH(BANK_DEPTH)
    ) dut (
        .clk_sys       (clk_sys),
        .clk_vga       (clk_vga),
        .clear_we      (clear_we),
        .clear_addr    (clear_addr),
        .bank_we       (bank_we),
        .bank_waddr    (bank_waddr),
        .bank_wdata    (bank_wdata),
        .vga_x         (vga_x),
        .vga_y         (vga_y),
        .vga_pixel_data(vga_pixel_data)
    );

    initial begin
        clk_sys = 1'b0;
        forever #10 clk_sys = ~clk_sys; // 50 MHz
    end

    initial begin
        clk_vga = 1'b0;
        forever #20 clk_vga = ~clk_vga; // 25 MHz
    end

    function [16:0] calc_bank_addr(input [9:0] x, input [8:0] y);
        reg [16:0] hy, hx;
        begin
            hy = {9'd0, y[8:1]};
            hx = {8'd0, x[9:1]};
            calc_bank_addr = (hy << 8) + (hy << 6) + hx;
        end
    endfunction

    task automatic write_single_pixel(
        input [9:0]  px,
        input [8:0]  py,
        input [11:0] pcol
    );
        reg [1:0]  bid;
        reg [16:0] baddr;
        begin
            bid   = {py[0], px[0]};
            baddr = calc_bank_addr(px, py);
            @(negedge clk_sys);
            clear_we                   = 1'b0;
            bank_we                    = (4'b0001 << bid);
            bank_waddr[bid*17 +: 17]   = baddr;
            bank_wdata[bid*12 +: 12]   = pcol;
            @(posedge clk_sys);
            @(negedge clk_sys);
            bank_we = 4'b0000;
        end
    endtask

    task automatic check_vga_read(
        input [255:0] label,
        input [9:0]   px,
        input [8:0]   py,
        input [11:0]  exp_col
    );
        begin
            @(negedge clk_vga);
            vga_x = px;
            vga_y = py;
            @(posedge clk_vga);
            #1;
            if (vga_pixel_data !== exp_col) begin
                $display("FAIL [%0s]: Port-B read at (%0d,%0d) [bank=%0d, addr=%0d] got 0x%03h, expected 0x%03h",
                         label, px, py, {py[0], px[0]}, calc_bank_addr(px, py), vga_pixel_data, exp_col);
                $fatal(1, "tb_framebuffer_bram readback mismatch");
            end
        end
    endtask

    integer b;
    reg [16:0] shared_addr;

    initial begin
        $display("==================================================");
        $display("  TB: tb_framebuffer_bram (4-Bank BRAM & Port-B)  ");
        $display("==================================================");

        clear_we   = 1'b0;
        clear_addr = 17'd0;
        bank_we    = 4'b0000;
        bank_waddr = {68{1'b0}};
        bank_wdata = {48{1'b0}};
        vga_x      = 10'd0;
        vga_y      = 9'd0;

        repeat (4) @(posedge clk_sys);

        // Test 1: Parallel 4-bank write to a 2x2 pixel quad (100,200), (101,200), (100,201), (101,201)
        shared_addr = calc_bank_addr(10'd100, 9'd200);
        if (shared_addr !== 17'd32050) begin
            $display("FAIL [Addr Formula]: calc_bank_addr(100,200) = %0d != 32050", shared_addr);
            $fatal(1, "tb_framebuffer_bram address formula check");
        end

        @(negedge clk_sys);
        bank_we = 4'b1111;
        for (b = 0; b < 4; b = b + 1) begin
            bank_waddr[b*17 +: 17] = shared_addr;
        end
        bank_wdata[0*12 +: 12] = 12'h1A0; // Bank 0: (100, 200)
        bank_wdata[1*12 +: 12] = 12'h2B1; // Bank 1: (101, 200)
        bank_wdata[2*12 +: 12] = 12'h3C2; // Bank 2: (100, 201)
        bank_wdata[3*12 +: 12] = 12'h4D3; // Bank 3: (101, 201)
        @(posedge clk_sys);
        @(negedge clk_sys);
        bank_we = 4'b0000;

        // Verify 1-cycle synchronous Port-B VGA readback across all 4 banks
        check_vga_read("Quad_Bank0_100_200", 10'd100, 9'd200, 12'h1A0);
        check_vga_read("Quad_Bank1_101_200", 10'd101, 9'd200, 12'h2B1);
        check_vga_read("Quad_Bank2_100_201", 10'd100, 9'd201, 12'h3C2);
        check_vga_read("Quad_Bank3_101_201", 10'd101, 9'd201, 12'h4D3);
        $display("PASS [Test 1]: 4-bank LSB interleaving {y[0],x[0]} and 1-cycle Port-B readback verified.");

        // Test 2: Viewport corners (0,0), (639,0), (0,479), (639,479) testing shift-add addressing
        write_single_pixel(10'd0,   9'd0,   12'hF01);
        write_single_pixel(10'd639, 9'd0,   12'hF02);
        write_single_pixel(10'd0,   9'd479, 12'hF03);
        write_single_pixel(10'd639, 9'd479, 12'hF04);

        check_vga_read("Corner_0_0",     10'd0,   9'd0,   12'hF01);
        check_vga_read("Corner_639_0",   10'd639, 9'd0,   12'hF02);
        check_vga_read("Corner_0_479",   10'd0,   9'd479, 12'hF03);
        check_vga_read("Corner_639_479", 10'd639, 9'd479, 12'hF04);
        $display("PASS [Test 2]: Shift-add addressing ((y>>1)*320 + (x>>1)) at all 4 viewport corners verified.");

        // Test 3: 4-bank parallel hardware clear (1 cycle per clear_addr clears all 4 banks simultaneously)
        @(negedge clk_sys);
        clear_we   = 1'b1;
        clear_addr = shared_addr; // Clears (100,200), (101,200), (100,201), (101,201) in 1 clk_sys cycle
        @(posedge clk_sys);
        @(negedge clk_sys);
        clear_addr = 17'd0;       // Clears (0,0)..(1,1)
        @(posedge clk_sys);
        @(negedge clk_sys);
        clear_addr = 17'd319;     // Clears (638,0)..(639,1)
        @(posedge clk_sys);
        @(negedge clk_sys);
        clear_addr = 17'd76480;   // Clears (0,478)..(1,479)
        @(posedge clk_sys);
        @(negedge clk_sys);
        clear_addr = 17'd76799;   // Clears (638,478)..(639,479)
        @(posedge clk_sys);
        @(negedge clk_sys);
        clear_we   = 1'b0;

        check_vga_read("Cleared_Bank0_100_200", 10'd100, 9'd200, 12'h000);
        check_vga_read("Cleared_Bank1_101_200", 10'd101, 9'd200, 12'h000);
        check_vga_read("Cleared_Bank2_100_201", 10'd100, 9'd201, 12'h000);
        check_vga_read("Cleared_Bank3_101_201", 10'd101, 9'd201, 12'h000);
        check_vga_read("Cleared_Corner_0_0",    10'd0,   9'd0,   12'h000);
        check_vga_read("Cleared_Corner_639_479",10'd639, 9'd479, 12'h000);
        $display("PASS [Test 3]: 4-bank parallel hardware clear verified.");

        // Test 4 (LOW-3): Out-of-bounds Port-B read (vga_x=639, vga_y=500 -> bank_addr=80319 >= 76800)
        check_vga_read("OOB_PortB_639_500", 10'd639, 9'd500, 12'h000);
        $display("PASS [Test 4]: Out-of-bounds Port-B read (vga_x=639, vga_y=500 -> 12'h000) verified.");

        $display("PASS: tb_framebuffer_bram ALL TESTS PASSED.");
        $finish;
    end

endmodule
