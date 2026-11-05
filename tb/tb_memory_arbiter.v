`timescale 1ns / 1ps

module tb_memory_arbiter;

    localparam COLOR_W = 12;

    reg                clk;
    reg                rst_n;

    // 4-core DUT signals
    reg  [3:0]         req4;
    reg  [4*10-1:0]    px4;
    reg  [4*9-1:0]     py4;
    reg  [4*12-1:0]    pcol4;
    wire [3:0]         grant4;
    wire [3:0]         bwe4;
    wire [4*17-1:0]    bwaddr4;
    wire [4*12-1:0]    bwdata4;

    // 8-core DUT signals
    reg  [7:0]         req8;
    reg  [8*10-1:0]    px8;
    reg  [8*9-1:0]     py8;
    reg  [8*12-1:0]    pcol8;
    wire [7:0]         grant8;
    wire [3:0]         bwe8;
    wire [4*17-1:0]    bwaddr8;
    wire [4*12-1:0]    bwdata8;

    memory_arbiter #(
        .NUM_CORES(4),
        .COLOR_W  (COLOR_W)
    ) dut4 (
        .clk             (clk),
        .rst_n           (rst_n),
        .core_req        (req4),
        .core_pixel_x    (px4),
        .core_pixel_y    (py4),
        .core_pixel_color(pcol4),
        .core_grant      (grant4),
        .bank_we         (bwe4),
        .bank_waddr      (bwaddr4),
        .bank_wdata      (bwdata4)
    );

    memory_arbiter #(
        .NUM_CORES(8),
        .COLOR_W  (COLOR_W)
    ) dut8 (
        .clk             (clk),
        .rst_n           (rst_n),
        .core_req        (req8),
        .core_pixel_x    (px8),
        .core_pixel_y    (py8),
        .core_pixel_color(pcol8),
        .core_grant      (grant8),
        .bank_we         (bwe8),
        .bank_waddr      (bwaddr8),
        .bank_wdata      (bwdata8)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    function [16:0] calc_bank_addr(input [9:0] x, input [8:0] y);
        reg [16:0] hy, hx;
        begin
            hy = {9'd0, y[8:1]};
            hx = {8'd0, x[9:1]};
            calc_bank_addr = (hy << 8) + (hy << 6) + hx;
        end
    endfunction

    integer i, c;
    integer grant_cnt4 [0:3];
    integer grant_cnt8 [0:7];
    integer pending8   [0:7];
    integer total_grants8;

    initial begin
        $display("==================================================");
        $display("  TB: tb_memory_arbiter (4-Core & 8-Core Crossbar)");
        $display("==================================================");

        rst_n = 1'b0;
        req4  = 4'b0000;
        px4   = {40{1'b0}};
        py4   = {36{1'b0}};
        pcol4 = {48{1'b0}};

        req8  = 8'h00;
        px8   = {80{1'b0}};
        py8   = {72{1'b0}};
        pcol8 = {96{1'b0}};

        repeat (4) @(posedge clk);
        #1;
        if (grant4 !== 4'b0000 || bwe4 !== 4'b0000 || grant8 !== 8'h00 || bwe8 !== 4'b0000) begin
            $display("FAIL [Reset]: Non-zero grants or bank_we when core_req=0");
            $fatal(1, "tb_memory_arbiter reset check failed");
        end
        @(negedge clk);
        rst_n = 1'b1;

        // Test 1: 4-core concurrent writes to 4 distinct banks {y[0], x[0]} = 00, 01, 10, 11
        @(negedge clk);
        req4 = 4'b1111;
        // Core 0 -> Bank 0 (x=10, y=20)
        px4[0*10 +: 10]   = 10'd10;  py4[0*9 +: 9] = 9'd20;  pcol4[0*12 +: 12] = 12'hA00;
        // Core 1 -> Bank 1 (x=11, y=20)
        px4[1*10 +: 10]   = 10'd11;  py4[1*9 +: 9] = 9'd20;  pcol4[1*12 +: 12] = 12'hB11;
        // Core 2 -> Bank 2 (x=10, y=21)
        px4[2*10 +: 10]   = 10'd10;  py4[2*9 +: 9] = 9'd21;  pcol4[2*12 +: 12] = 12'hC22;
        // Core 3 -> Bank 3 (x=11, y=21)
        px4[3*10 +: 10]   = 10'd11;  py4[3*9 +: 9] = 9'd21;  pcol4[3*12 +: 12] = 12'hD33;

        #1;
        if (grant4 !== 4'b1111 || bwe4 !== 4'b1111) begin
            $display("FAIL [Test 1]: Expected grant4=1111, bwe4=1111, got grant4=%b bwe4=%b", grant4, bwe4);
            $fatal(1, "tb_memory_arbiter 4-bank parallel grant failed");
        end
        for (c = 0; c < 4; c = c + 1) begin
            if (bwaddr4[c*17 +: 17] !== calc_bank_addr(10'd10, 9'd20) ||
                bwdata4[c*12 +: 12] !== pcol4[c*12 +: 12]) begin
                $display("FAIL [Test 1 Bank %0d]: addr=%0d (exp %0d), data=0x%03h (exp 0x%03h)",
                         c, bwaddr4[c*17 +: 17], calc_bank_addr(10'd10, 9'd20),
                         bwdata4[c*12 +: 12], pcol4[c*12 +: 12]);
                $fatal(1, "tb_memory_arbiter 4-bank address/data mismatch");
            end
        end
        @(posedge clk);
        $display("PASS [Test 1]: 4-core conflict-free parallel writes to 4 distinct banks in 1 cycle verified.");

        // Test 2: 4-core same-bank collision round-robin fairness (all 4 cores target Bank 0)
        for (c = 0; c < 4; c = c + 1) begin
            grant_cnt4[c]        = 0;
            px4[c*10 +: 10]      = 10'd100 + (c * 2); // even x
            py4[c*9 +: 9]        = 9'd50;             // even y -> Bank 0
            pcol4[c*12 +: 12]    = 12'h100 + c[11:0];
        end
        req4 = 4'b1111;

        for (i = 0; i < 8; i = i + 1) begin
            #1;
            if (bwe4 !== 4'b0001) begin
                $display("FAIL [Test 2 cyc %0d]: Expected bwe4=0001, got %b", i, bwe4);
                $fatal(1, "tb_memory_arbiter 4-core bank_we mismatch");
            end
            // Expect one-hot grant advancing every cycle
            if (grant4 !== (4'b0001 << ((i + 1) % 4)) && grant4 !== (4'b0001 << (i % 4))) begin
                // Note: Test 1 granted core 0 on bank 0, so rr_ptr[0] is either 1 or 0
                $display("FAIL [Test 2 cyc %0d]: Unexpected grant4=%b", i, grant4);
                $fatal(1, "tb_memory_arbiter 4-core round-robin order violation");
            end
            for (c = 0; c < 4; c = c + 1) begin
                if (grant4[c]) grant_cnt4[c] = grant_cnt4[c] + 1;
            end
            @(posedge clk);
        end
        for (c = 0; c < 4; c = c + 1) begin
            if (grant_cnt4[c] !== 2) begin
                $display("FAIL [Test 2 Fairness]: Core %0d granted %0d times (expected 2)", c, grant_cnt4[c]);
                $fatal(1, "tb_memory_arbiter 4-core fairness failure");
            end
        end
        req4 = 4'b0000;
        $display("PASS [Test 2]: 4-core same-bank collision round-robin fairness (2 grants/core over 8 cycles) verified.");

        // Test 3: 8-core same-bank collision round-robin fairness (all 8 cores target Bank 3)
        @(negedge clk);
        for (c = 0; c < 8; c = c + 1) begin
            grant_cnt8[c]     = 0;
            px8[c*10 +: 10]   = 10'd201 + (c * 2); // odd x
            py8[c*9 +: 9]     = 9'd101;            // odd y -> Bank 3
            pcol8[c*12 +: 12] = 12'h800 + c[11:0];
        end
        req8 = 8'hFF;

        for (i = 0; i < 16; i = i + 1) begin
            #1;
            if (bwe8 !== 4'b1000) begin
                $display("FAIL [Test 3 cyc %0d]: Expected bwe8=1000, got %b", i, bwe8);
                $fatal(1, "tb_memory_arbiter 8-core bank_we mismatch");
            end
            if (grant8 !== (8'h01 << (i % 8))) begin
                $display("FAIL [Test 3 cyc %0d]: Expected grant8=%b, got %b", i, (8'h01 << (i % 8)), grant8);
                $fatal(1, "tb_memory_arbiter 8-core round-robin order failure");
            end
            for (c = 0; c < 8; c = c + 1) begin
                if (grant8[c]) grant_cnt8[c] = grant_cnt8[c] + 1;
            end
            @(posedge clk);
        end
        for (c = 0; c < 8; c = c + 1) begin
            if (grant_cnt8[c] !== 2) begin
                $display("FAIL [Test 3 Fairness]: Core %0d granted %0d times (expected 2)", c, grant_cnt8[c]);
                $fatal(1, "tb_memory_arbiter 8-core fairness failure");
            end
        end
        $display("PASS [Test 3]: 8-core same-bank collision round-robin fairness (2 grants/core over 16 cycles) verified.");

        // Test 4: 8-core mixed-bank workload confirming zero dropped grants
        @(negedge clk);
        total_grants8 = 0;
        for (c = 0; c < 8; c = c + 1) begin
            pending8[c]       = 10; // each core wants to write 10 pixels
            req8[c]           = 1'b1;
            px8[c*10 +: 10]   = c[9:0] * 10'd7 + 10'd3;
            py8[c*9 +: 9]     = c[8:0] * 9'd5  + 9'd2;
            pcol8[c*12 +: 12] = 12'h300 + c[11:0];
        end

        i = 0;
        while (req8 !== 8'h00 && i < 200) begin
            #1;
            for (c = 0; c < 8; c = c + 1) begin
                if (grant8[c]) begin
                    if (!req8[c]) begin
                        $display("FAIL [Test 4]: Unrequested grant on core %0d", c);
                        $fatal(1, "tb_memory_arbiter spurious grant");
                    end
                    total_grants8 = total_grants8 + 1;
                end
            end
            @(posedge clk);
            @(negedge clk);
            for (c = 0; c < 8; c = c + 1) begin
                if (grant8[c]) begin
                    pending8[c] = pending8[c] - 1;
                    if (pending8[c] == 0) begin
                        req8[c] = 1'b0;
                    end else begin
                        px8[c*10 +: 10] = px8[c*10 +: 10] + 10'd1;
                        py8[c*9 +: 9]   = py8[c*9 +: 9]   + 9'd1;
                    end
                end
            end
            i = i + 1;
        end

        if (total_grants8 !== 80 || req8 !== 8'h00) begin
            $display("FAIL [Test 4]: total_grants8=%0d (expected 80), req8=%b", total_grants8, req8);
            $fatal(1, "tb_memory_arbiter dropped grant failure");
        end
        $display("PASS [Test 4]: 80/80 mixed-bank requests granted in %0d cycles with zero dropped grants.", i);
        $display("PASS: tb_memory_arbiter ALL TESTS PASSED.");
        $finish;
    end

endmodule
