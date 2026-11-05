`timescale 1ns / 1ps

module tb_vertex_rom;

    localparam COLOR_W = 12;

    reg                clk;
    reg                model_sel;
    reg  [4:0]         edge_idx;
    wire [4:0]         num_edges;
    wire signed [15:0] v0_x;
    wire signed [15:0] v0_y;
    wire signed [15:0] v0_z;
    wire signed [15:0] v1_x;
    wire signed [15:0] v1_y;
    wire signed [15:0] v1_z;
    wire [COLOR_W-1:0] edge_color;

    vertex_rom #(
        .COLOR_W(COLOR_W)
    ) dut (
        .clk       (clk),
        .model_sel (model_sel),
        .edge_idx  (edge_idx),
        .num_edges (num_edges),
        .v0_x      (v0_x),
        .v0_y      (v0_y),
        .v0_z      (v0_z),
        .v1_x      (v1_x),
        .v1_y      (v1_y),
        .v1_z      (v1_z),
        .edge_color(edge_color)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    // Golden reference tables for Model 0 (16 edges) and Model 1 (24 edges)
    reg signed [15:0] m0_v0x [0:15], m0_v0y [0:15], m0_v0z [0:15];
    reg signed [15:0] m0_v1x [0:15], m0_v1y [0:15], m0_v1z [0:15];
    reg [11:0]        m0_col [0:15];

    reg signed [15:0] m1_v0x [0:23], m1_v0y [0:23], m1_v0z [0:23];
    reg signed [15:0] m1_v1x [0:23], m1_v1y [0:23], m1_v1z [0:23];
    reg [11:0]        m1_col [0:23];

    task set_m0(
        input integer idx,
        input signed [15:0] x0, input signed [15:0] y0, input signed [15:0] z0,
        input signed [15:0] x1, input signed [15:0] y1, input signed [15:0] z1,
        input [11:0] col
    );
        begin
            m0_v0x[idx] = x0; m0_v0y[idx] = y0; m0_v0z[idx] = z0;
            m0_v1x[idx] = x1; m0_v1y[idx] = y1; m0_v1z[idx] = z1;
            m0_col[idx] = col;
        end
    endtask

    task set_m1(
        input integer idx,
        input signed [15:0] x0, input signed [15:0] y0, input signed [15:0] z0,
        input signed [15:0] x1, input signed [15:0] y1, input signed [15:0] z1,
        input [11:0] col
    );
        begin
            m1_v0x[idx] = x0; m1_v0y[idx] = y0; m1_v0z[idx] = z0;
            m1_v1x[idx] = x1; m1_v1y[idx] = y1; m1_v1z[idx] = z1;
            m1_col[idx] = col;
        end
    endtask

    integer i;

    initial begin
        $display("==================================================");
        $display("  TB: tb_vertex_rom (Model 0 & Model 1 Tables)    ");
        $display("==================================================");

        // Populate Model 0 (16-Edge Cube + Roof Pyramid)
        set_m0( 0, -16'sd256, -16'sd256, -16'sd256,  16'sd256, -16'sd256, -16'sd256, 12'h0FF);
        set_m0( 1,  16'sd256, -16'sd256, -16'sd256,  16'sd256,  16'sd256, -16'sd256, 12'h0FF);
        set_m0( 2,  16'sd256,  16'sd256, -16'sd256, -16'sd256,  16'sd256, -16'sd256, 12'h0FF);
        set_m0( 3, -16'sd256,  16'sd256, -16'sd256, -16'sd256, -16'sd256, -16'sd256, 12'h0FF);
        set_m0( 4, -16'sd256, -16'sd256,  16'sd256,  16'sd256, -16'sd256,  16'sd256, 12'hF0F);
        set_m0( 5,  16'sd256, -16'sd256,  16'sd256,  16'sd256,  16'sd256,  16'sd256, 12'hF0F);
        set_m0( 6,  16'sd256,  16'sd256,  16'sd256, -16'sd256,  16'sd256,  16'sd256, 12'hF0F);
        set_m0( 7, -16'sd256,  16'sd256,  16'sd256, -16'sd256, -16'sd256,  16'sd256, 12'hF0F);
        set_m0( 8, -16'sd256, -16'sd256, -16'sd256, -16'sd256, -16'sd256,  16'sd256, 12'hFF0);
        set_m0( 9,  16'sd256, -16'sd256, -16'sd256,  16'sd256, -16'sd256,  16'sd256, 12'hFF0);
        set_m0(10,  16'sd256,  16'sd256, -16'sd256,  16'sd256,  16'sd256,  16'sd256, 12'hFF0);
        set_m0(11, -16'sd256,  16'sd256, -16'sd256, -16'sd256,  16'sd256,  16'sd256, 12'hFF0);
        set_m0(12, -16'sd256,  16'sd256, -16'sd256,  16'sd0,    16'sd384,  16'sd0,   12'h0F0);
        set_m0(13,  16'sd256,  16'sd256, -16'sd256,  16'sd0,    16'sd384,  16'sd0,   12'h0F0);
        set_m0(14,  16'sd256,  16'sd256,  16'sd256,  16'sd0,    16'sd384,  16'sd0,   12'h0F0);
        set_m0(15, -16'sd256,  16'sd256,  16'sd256,  16'sd0,    16'sd384,  16'sd0,   12'h0F0);

        // Populate Model 1 (24-Edge Octahedron + Inner Cube)
        set_m1( 0,  16'sd0,    16'sd384,  16'sd0,    16'sd384,  16'sd0,    16'sd0,   12'hF80);
        set_m1( 1,  16'sd0,    16'sd384,  16'sd0,   -16'sd384,  16'sd0,    16'sd0,   12'hF80);
        set_m1( 2,  16'sd0,    16'sd384,  16'sd0,    16'sd0,    16'sd0,    16'sd384, 12'hF80);
        set_m1( 3,  16'sd0,    16'sd384,  16'sd0,    16'sd0,    16'sd0,   -16'sd384, 12'hF80);
        set_m1( 4,  16'sd0,   -16'sd384,  16'sd0,    16'sd384,  16'sd0,    16'sd0,   12'hF08);
        set_m1( 5,  16'sd0,   -16'sd384,  16'sd0,   -16'sd384,  16'sd0,    16'sd0,   12'hF08);
        set_m1( 6,  16'sd0,   -16'sd384,  16'sd0,    16'sd0,    16'sd0,    16'sd384, 12'hF08);
        set_m1( 7,  16'sd0,   -16'sd384,  16'sd0,    16'sd0,    16'sd0,   -16'sd384, 12'hF08);
        set_m1( 8,  16'sd384,  16'sd0,    16'sd0,    16'sd0,    16'sd0,    16'sd384, 12'h0F8);
        set_m1( 9,  16'sd0,    16'sd0,    16'sd384, -16'sd384,  16'sd0,    16'sd0,   12'h0F8);
        set_m1(10, -16'sd384,  16'sd0,    16'sd0,    16'sd0,    16'sd0,   -16'sd384, 12'h0F8);
        set_m1(11,  16'sd0,    16'sd0,   -16'sd384,  16'sd384,  16'sd0,    16'sd0,   12'h0F8);
        set_m1(12, -16'sd128, -16'sd128, -16'sd128,  16'sd128, -16'sd128, -16'sd128, 12'hFFF);
        set_m1(13,  16'sd128, -16'sd128, -16'sd128,  16'sd128,  16'sd128, -16'sd128, 12'hFFF);
        set_m1(14,  16'sd128,  16'sd128, -16'sd128, -16'sd128,  16'sd128, -16'sd128, 12'hFFF);
        set_m1(15, -16'sd128,  16'sd128, -16'sd128, -16'sd128, -16'sd128, -16'sd128, 12'hFFF);
        set_m1(16, -16'sd128, -16'sd128,  16'sd128,  16'sd128, -16'sd128,  16'sd128, 12'h8CF);
        set_m1(17,  16'sd128, -16'sd128,  16'sd128,  16'sd128,  16'sd128,  16'sd128, 12'h8CF);
        set_m1(18,  16'sd128,  16'sd128,  16'sd128, -16'sd128,  16'sd128,  16'sd128, 12'h8CF);
        set_m1(19, -16'sd128,  16'sd128,  16'sd128, -16'sd128, -16'sd128,  16'sd128, 12'h8CF);
        set_m1(20, -16'sd128, -16'sd128, -16'sd128, -16'sd128, -16'sd128,  16'sd128, 12'hFF8);
        set_m1(21,  16'sd128, -16'sd128, -16'sd128,  16'sd128, -16'sd128,  16'sd128, 12'hFF8);
        set_m1(22,  16'sd128,  16'sd128, -16'sd128,  16'sd128,  16'sd128,  16'sd128, 12'hFF8);
        set_m1(23, -16'sd128,  16'sd128, -16'sd128, -16'sd128,  16'sd128,  16'sd128, 12'hFF8);

        // Test 1: Model 0 (model_sel = 0)
        model_sel = 1'b0;
        edge_idx  = 5'd0;
        #1;
        if (num_edges !== 5'd16) begin
            $display("FAIL [Model 0 num_edges]: got %0d, expected 16", num_edges);
            $fatal(1, "tb_vertex_rom Model 0 num_edges mismatch");
        end

        for (i = 0; i < 32; i = i + 1) begin
            @(negedge clk);
            edge_idx = i[4:0];
            @(posedge clk);
            #1;
            if (i < 16) begin
                if (v0_x !== m0_v0x[i] || v0_y !== m0_v0y[i] || v0_z !== m0_v0z[i] ||
                    v1_x !== m0_v1x[i] || v1_y !== m0_v1y[i] || v1_z !== m0_v1z[i] ||
                    edge_color !== m0_col[i]) begin
                    $display("FAIL [Model 0 edge %0d]: got (%0d,%0d,%0d)->(%0d,%0d,%0d) col=0x%03h, exp (%0d,%0d,%0d)->(%0d,%0d,%0d) col=0x%03h",
                             i, v0_x, v0_y, v0_z, v1_x, v1_y, v1_z, edge_color,
                             m0_v0x[i], m0_v0y[i], m0_v0z[i], m0_v1x[i], m0_v1y[i], m0_v1z[i], m0_col[i]);
                    $fatal(1, "tb_vertex_rom Model 0 data mismatch");
                end
            end else begin
                if (v0_x !== 16'sd0 || v0_y !== 16'sd0 || v0_z !== 16'sd0 ||
                    v1_x !== 16'sd0 || v1_y !== 16'sd0 || v1_z !== 16'sd0 ||
                    edge_color !== 12'h000) begin
                    $display("FAIL [Model 0 OOB edge %0d]: expected all zeros", i);
                    $fatal(1, "tb_vertex_rom Model 0 OOB non-zero");
                end
            end
        end
        $display("PASS [Test 1]: Model 0 (num_edges=16, edges 0..15 + OOB 16..31) verified.");

        // Test 2: Model 1 (model_sel = 1)
        model_sel = 1'b1;
        #1;
        if (num_edges !== 5'd24) begin
            $display("FAIL [Model 1 num_edges]: got %0d, expected 24", num_edges);
            $fatal(1, "tb_vertex_rom Model 1 num_edges mismatch");
        end

        for (i = 0; i < 32; i = i + 1) begin
            @(negedge clk);
            edge_idx = i[4:0];
            @(posedge clk);
            #1;
            if (i < 24) begin
                if (v0_x !== m1_v0x[i] || v0_y !== m1_v0y[i] || v0_z !== m1_v0z[i] ||
                    v1_x !== m1_v1x[i] || v1_y !== m1_v1y[i] || v1_z !== m1_v1z[i] ||
                    edge_color !== m1_col[i]) begin
                    $display("FAIL [Model 1 edge %0d]: got (%0d,%0d,%0d)->(%0d,%0d,%0d) col=0x%03h, exp (%0d,%0d,%0d)->(%0d,%0d,%0d) col=0x%03h",
                             i, v0_x, v0_y, v0_z, v1_x, v1_y, v1_z, edge_color,
                             m1_v0x[i], m1_v0y[i], m1_v0z[i], m1_v1x[i], m1_v1y[i], m1_v1z[i], m1_col[i]);
                    $fatal(1, "tb_vertex_rom Model 1 data mismatch");
                end
            end else begin
                if (v0_x !== 16'sd0 || v0_y !== 16'sd0 || v0_z !== 16'sd0 ||
                    v1_x !== 16'sd0 || v1_y !== 16'sd0 || v1_z !== 16'sd0 ||
                    edge_color !== 12'h000) begin
                    $display("FAIL [Model 1 OOB edge %0d]: expected all zeros", i);
                    $fatal(1, "tb_vertex_rom Model 1 OOB non-zero");
                end
            end
        end
        $display("PASS [Test 2]: Model 1 (num_edges=24, edges 0..23 + OOB 24..31) verified.");
        $display("PASS: tb_vertex_rom ALL TESTS PASSED.");
        $finish;
    end

endmodule
