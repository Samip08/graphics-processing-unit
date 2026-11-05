`timescale 1ns / 1ps

module tb_core_dispatcher;

    localparam NUM_CORES  = 4;
    localparam COLOR_W    = 12;
    localparam BANK_DEPTH = 76800;

    reg                     clk;
    reg                     rst_n;
    reg                     render_trigger;
    reg                     auto_rotate;
    reg  [5:0]              rot_btn;
    reg  signed [15:0]      init_angle_x;
    reg  signed [15:0]      init_angle_y;
    reg  signed [15:0]      init_angle_z;
    reg                     clear_en;
    reg  [4:0]              num_edges;
    wire [4:0]              rom_edge_idx;
    reg  signed [15:0]      rom_v0_x, rom_v0_y, rom_v0_z;
    reg  signed [15:0]      rom_v1_x, rom_v1_y, rom_v1_z;
    reg  [COLOR_W-1:0]      rom_edge_color;
    wire                    fb_clear_we;
    wire [16:0]             fb_clear_addr;
    reg  [NUM_CORES-1:0]    core_busy;
    wire [NUM_CORES-1:0]    core_start;
    wire signed [15:0]      dispatch_v0_x, dispatch_v0_y, dispatch_v0_z;
    wire signed [15:0]      dispatch_v1_x, dispatch_v1_y, dispatch_v1_z;
    wire [COLOR_W-1:0]      dispatch_color;
    wire signed [15:0]      angle_x, angle_y, angle_z;
    wire                    frame_busy;
    wire                    frame_done;

    core_dispatcher #(
        .NUM_CORES (NUM_CORES),
        .COLOR_W   (COLOR_W),
        .BANK_DEPTH(BANK_DEPTH)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .render_trigger(render_trigger),
        .auto_rotate   (auto_rotate),
        .rot_btn       (rot_btn),
        .init_angle_x  (init_angle_x),
        .init_angle_y  (init_angle_y),
        .init_angle_z  (init_angle_z),
        .clear_en      (clear_en),
        .num_edges     (num_edges),
        .rom_edge_idx  (rom_edge_idx),
        .rom_v0_x      (rom_v0_x),
        .rom_v0_y      (rom_v0_y),
        .rom_v0_z      (rom_v0_z),
        .rom_v1_x      (rom_v1_x),
        .rom_v1_y      (rom_v1_y),
        .rom_v1_z      (rom_v1_z),
        .rom_edge_color(rom_edge_color),
        .fb_clear_we   (fb_clear_we),
        .fb_clear_addr (fb_clear_addr),
        .core_busy     (core_busy),
        .core_start    (core_start),
        .dispatch_v0_x (dispatch_v0_x),
        .dispatch_v0_y (dispatch_v0_y),
        .dispatch_v0_z (dispatch_v0_z),
        .dispatch_v1_x (dispatch_v1_x),
        .dispatch_v1_y (dispatch_v1_y),
        .dispatch_v1_z (dispatch_v1_z),
        .dispatch_color(dispatch_color),
        .angle_x       (angle_x),
        .angle_y       (angle_y),
        .angle_z       (angle_z),
        .frame_busy    (frame_busy),
        .frame_done    (frame_done)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    // Synchronous 1-cycle ROM mock producing deterministic distinct coordinates per edge_idx
    always @(posedge clk) begin
        rom_v0_x       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd1;
        rom_v0_y       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd2;
        rom_v0_z       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd3;
        rom_v1_x       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd4;
        rom_v1_y       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd5;
        rom_v1_z       <= $signed({11'd0, rom_edge_idx}) * 16'sd10 + 16'sd6;
        rom_edge_color <= {7'h2A, rom_edge_idx};
    end

    // Behavioral compute_core busy timer per core (1-cycle delayed busy assertion)
    integer core_timer [0:NUM_CORES-1];
    integer c;
    integer dispatch_count;
    integer clear_count;
    reg [16:0] expected_clear_addr;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            core_busy <= {NUM_CORES{1'b0}};
            for (c = 0; c < NUM_CORES; c = c + 1) core_timer[c] <= 0;
        end else begin
            for (c = 0; c < NUM_CORES; c = c + 1) begin
                if (core_start[c]) begin
                    if (core_busy[c]) begin
                        $display("FAIL [Core %0d]: Dispatched while core_busy==1!", c);
                        $fatal(1, "tb_core_dispatcher double dispatch to busy core");
                    end
                    core_busy[c]  <= 1'b1;
                    core_timer[c] <= 12 + (c * 4);
                end else if (core_timer[c] > 0) begin
                    if (core_timer[c] == 1) begin
                        core_busy[c] <= 1'b0;
                    end
                    core_timer[c] <= core_timer[c] - 1;
                end
            end
        end
    end

    integer cyc;
    integer start_ones;
    integer started_core;

    initial begin
        $display("==================================================");
        $display("  TB: tb_core_dispatcher (Clear, Angles, Dispatch)");
        $display("==================================================");

        rst_n          = 1'b0;
        render_trigger = 1'b0;
        auto_rotate    = 1'b0;
        rot_btn        = 6'b000000;
        init_angle_x   = 16'sd2048;
        init_angle_y   = 16'sd4096;
        init_angle_z   = 16'sd1024;
        clear_en       = 1'b1;
        num_edges      = 5'd16;

        repeat (4) @(posedge clk);
        #1;
        if (angle_x !== 16'sd2048 || angle_y !== 16'sd4096 || angle_z !== 16'sd1024 ||
            frame_busy !== 1'b0 || frame_done !== 1'b0 || fb_clear_we !== 1'b0 || core_start !== 4'b0000) begin
            $display("FAIL [Reset]: Unexpected initial outputs");
            $fatal(1, "tb_core_dispatcher reset check failed");
        end
        $display("PASS [Test 1]: Reset initialization verified (angles = 2048, 4096, 1024).");

        @(negedge clk);
        rst_n = 1'b1;

        // Frame 1: clear_en = 1, rot_btn = 6'b010101 (+512 on X, Y, Z), auto_rotate = 0, num_edges = 16
        @(negedge clk);
        clear_en       = 1'b1;
        num_edges      = 5'd16;
        rot_btn        = 6'b010101;
        auto_rotate    = 1'b0;
        render_trigger      = 1'b1;
        clear_count         = 0;
        expected_clear_addr = 17'd0;
        dispatch_count      = 0;
        cyc                 = 0;

        while (frame_done !== 1'b1 && cyc < (BANK_DEPTH + 5000)) begin
            @(posedge clk);
            #1;
            render_trigger = 1'b0;
            if (fb_clear_we === 1'b1) begin
                if (fb_clear_addr !== expected_clear_addr) begin
                    $display("FAIL [Clear Sweep]: fb_clear_addr=%0d, expected=%0d", fb_clear_addr, expected_clear_addr);
                    $fatal(1, "tb_core_dispatcher clear address order error");
                end
                clear_count         = clear_count + 1;
                expected_clear_addr = expected_clear_addr + 17'd1;
            end

            if (core_start !== 4'b0000) begin
                start_ones   = 0;
                started_core = -1;
                for (c = 0; c < NUM_CORES; c = c + 1) begin
                    if (core_start[c]) begin
                        start_ones   = start_ones + 1;
                        started_core = c;
                    end
                end
                if (start_ones !== 1 || started_core < 0) begin
                    $display("FAIL [Dispatch]: core_start=%b is not one-hot (started_core=%0d)", core_start, started_core);
                    $fatal(1, "tb_core_dispatcher non-one-hot core_start");
                end
                if (dispatch_v0_x !== (dispatch_count * 10 + 1) ||
                    dispatch_v1_z !== (dispatch_count * 10 + 6) ||
                    dispatch_color !== {7'h2A, dispatch_count[4:0]}) begin
                    $display("FAIL [Dispatch Data Edge %0d]: v0_x=%0d v1_z=%0d col=0x%03h",
                             dispatch_count, dispatch_v0_x, dispatch_v1_z, dispatch_color);
                    $fatal(1, "tb_core_dispatcher dispatched edge payload mismatch");
                end
                dispatch_count = dispatch_count + 1;
            end
            cyc = cyc + 1;
        end

        if (frame_done !== 1'b1) begin
            $display("FAIL [Frame 1]: Timeout waiting for frame_done");
            $fatal(1, "tb_core_dispatcher Frame 1 timeout");
        end
        if (frame_busy !== 1'b0 || core_busy !== 4'b0000) begin
            $display("FAIL [Frame 1 Done]: frame_busy=%b core_busy=%b when frame_done==1", frame_busy, core_busy);
            $fatal(1, "tb_core_dispatcher premature frame_done");
        end
        if (clear_count !== BANK_DEPTH) begin
            $display("FAIL [Frame 1 Clear]: clear_count=%0d, expected %0d", clear_count, BANK_DEPTH);
            $fatal(1, "tb_core_dispatcher clear cycle count mismatch");
        end
        if (dispatch_count !== 16) begin
            $display("FAIL [Frame 1 Dispatch]: dispatch_count=%0d, expected 16", dispatch_count);
            $fatal(1, "tb_core_dispatcher edge count mismatch");
        end
        if (angle_x !== (16'sd2048 + 16'sd512) ||
            angle_y !== (16'sd4096 + 16'sd512) ||
            angle_z !== (16'sd1024 + 16'sd512)) begin
            $display("FAIL [Frame 1 Angles]: got (%0d,%0d,%0d), exp (2560, 4608, 1536)", angle_x, angle_y, angle_z);
            $fatal(1, "tb_core_dispatcher manual button angle update mismatch");
        end
        $display("PASS [Test 2]: Frame 1 clear sweep (0..%0d), manual button angles (+512), and 16-edge dispatch verified.",
                 BANK_DEPTH - 1);

        // Wait 1 clock cycle so Frame 1's 1-cycle frame_done pulse clears to 0
        @(posedge clk);
        @(negedge clk);
        clear_en       = 1'b0;
        num_edges      = 5'd24;
        rot_btn        = 6'b101010;
        auto_rotate    = 1'b1;
        render_trigger = 1'b1;
        clear_count    = 0;
        dispatch_count = 0;
        cyc            = 0;

        while (frame_done !== 1'b1 && cyc < 5000) begin
            @(posedge clk);
            #1;
            render_trigger = 1'b0;
            if (fb_clear_we === 1'b1) clear_count = clear_count + 1;
            if (core_start !== 4'b0000) dispatch_count = dispatch_count + 1;
            cyc = cyc + 1;
        end

        if (frame_done !== 1'b1) begin
            $display("FAIL [Frame 2]: Timeout waiting for frame_done");
            $fatal(1, "tb_core_dispatcher Frame 2 timeout");
        end
        if (clear_count !== 0) begin
            $display("FAIL [Frame 2]: Expected 0 clear cycles when clear_en=0, got %0d", clear_count);
            $fatal(1, "tb_core_dispatcher clear_en=0 violation");
        end
        if (dispatch_count !== 24) begin
            $display("FAIL [Frame 2]: Expected 24 dispatched edges, got %0d", dispatch_count);
            $fatal(1, "tb_core_dispatcher 24-edge dispatch mismatch");
        end
        if (angle_x !== (16'sd2048 + 16'sd180) ||
            angle_y !== (16'sd4096 + 16'sd310) ||
            angle_z !== (16'sd1024 + 16'sd95)) begin
            $display("FAIL [Frame 2 Angles]: got (%0d,%0d,%0d), exp (%0d,%0d,%0d)",
                     angle_x, angle_y, angle_z, 2048+180, 4096+310, 1024+95);
            $fatal(1, "tb_core_dispatcher auto_rotate + rot_btn angle mismatch");
        end
        $display("PASS [Test 3]: Frame 2 (clear_en=0, auto_rotate=1, rot_btn=-512, 24 edges) verified.");

        // Frame 3 (LOW-2): num_edges = 0 and simultaneous opposite button press rot_btn = 6'b111111
        @(posedge clk);
        @(negedge clk);
        clear_en       = 1'b0;
        num_edges      = 5'd0;
        rot_btn        = 6'b111111;
        auto_rotate    = 1'b0;
        render_trigger = 1'b1;
        clear_count    = 0;
        dispatch_count = 0;
        cyc            = 0;

        while (frame_done !== 1'b1 && cyc < 500) begin
            @(posedge clk);
            #1;
            render_trigger = 1'b0;
            if (fb_clear_we === 1'b1) clear_count = clear_count + 1;
            if (core_start !== 4'b0000) dispatch_count = dispatch_count + 1;
            cyc = cyc + 1;
        end

        if (frame_done !== 1'b1) begin
            $display("FAIL [Frame 3 LOW-2]: Timeout waiting for frame_done when num_edges=0");
            $fatal(1, "tb_core_dispatcher Frame 3 timeout");
        end
        if (clear_count !== 0 || dispatch_count !== 0) begin
            $display("FAIL [Frame 3 LOW-2]: Expected 0 clears and 0 dispatches, got clear=%0d dispatch=%0d",
                     clear_count, dispatch_count);
            $fatal(1, "tb_core_dispatcher num_edges=0 non-zero activity");
        end
        if (angle_x !== (16'sd2048 + 16'sd180) ||
            angle_y !== (16'sd4096 + 16'sd310) ||
            angle_z !== (16'sd1024 + 16'sd95)) begin
            $display("FAIL [Frame 3 LOW-2]: Opposite buttons 6'b111111 did not algebraically cancel: got (%0d,%0d,%0d)",
                     angle_x, angle_y, angle_z);
            $fatal(1, "tb_core_dispatcher rot_btn=6'b111111 cancellation failure");
        end
        $display("PASS [Test 4]: Frame 3 (num_edges=0 -> 0 dispatches, rot_btn=6'b111111 algebraic cancellation) verified.");
        $display("PASS: tb_core_dispatcher ALL TESTS PASSED.");
        $finish;
    end

endmodule
