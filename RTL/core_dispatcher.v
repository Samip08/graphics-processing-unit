`timescale 1ns / 1ps

module core_dispatcher #(
    parameter NUM_CORES  = 4,
    parameter COLOR_W    = 12,
    parameter BANK_DEPTH = 76800
)(
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     render_trigger,
    input  wire                     auto_rotate,
    input  wire [5:0]               rot_btn,
    input  wire signed [15:0]       init_angle_x,
    input  wire signed [15:0]       init_angle_y,
    input  wire signed [15:0]       init_angle_z,
    input  wire                     clear_en,
    input  wire [4:0]               num_edges,
    output reg  [4:0]               rom_edge_idx,
    input  wire signed [15:0]       rom_v0_x,
    input  wire signed [15:0]       rom_v0_y,
    input  wire signed [15:0]       rom_v0_z,
    input  wire signed [15:0]       rom_v1_x,
    input  wire signed [15:0]       rom_v1_y,
    input  wire signed [15:0]       rom_v1_z,
    input  wire [COLOR_W-1:0]       rom_edge_color,
    output reg                      fb_clear_we,
    output reg  [16:0]              fb_clear_addr,
    input  wire [NUM_CORES-1:0]     core_busy,
    output reg  [NUM_CORES-1:0]     core_start,
    output reg  signed [15:0]       dispatch_v0_x,
    output reg  signed [15:0]       dispatch_v0_y,
    output reg  signed [15:0]       dispatch_v0_z,
    output reg  signed [15:0]       dispatch_v1_x,
    output reg  signed [15:0]       dispatch_v1_y,
    output reg  signed [15:0]       dispatch_v1_z,
    output reg  [COLOR_W-1:0]       dispatch_color,
    output reg  signed [15:0]       angle_x,
    output reg  signed [15:0]       angle_y,
    output reg  signed [15:0]       angle_z,
    output reg                      frame_busy,
    output reg                      frame_done
);

    localparam [2:0] ST_IDLE      = 3'd0,
                     ST_CLEAR     = 3'd1,
                     ST_ROM_FETCH = 3'd2,
                     ST_DISPATCH  = 3'd3,
                     ST_WAIT_ALL  = 3'd4;

    reg [2:0] state;

    wire [NUM_CORES-1:0] core_busy_eff = core_busy | core_start;

    reg       found_free;
    reg [3:0] free_idx;
    integer   i;

    always @(*) begin
        found_free = 1'b0;
        free_idx   = 4'd0;
        for (i = 0; i < NUM_CORES; i = i + 1) begin
            if (!found_free && !core_busy_eff[i]) begin
                found_free = 1'b1;
                free_idx   = i[3:0];
            end
        end
    end

    wire signed [15:0] step_ax = (rot_btn[0] ? 16'sd512 : 16'sd0)
                               - (rot_btn[1] ? 16'sd512 : 16'sd0)
                               + (auto_rotate ? 16'sd180 : 16'sd0);
    wire signed [15:0] step_ay = (rot_btn[2] ? 16'sd512 : 16'sd0)
                               - (rot_btn[3] ? 16'sd512 : 16'sd0)
                               + (auto_rotate ? 16'sd310 : 16'sd0);
    wire signed [15:0] step_az = (rot_btn[4] ? 16'sd512 : 16'sd0)
                               - (rot_btn[5] ? 16'sd512 : 16'sd0)
                               + (auto_rotate ? 16'sd95  : 16'sd0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= ST_IDLE;
            rom_edge_idx   <= 5'd0;
            fb_clear_we    <= 1'b0;
            fb_clear_addr  <= 17'd0;
            core_start     <= {NUM_CORES{1'b0}};
            dispatch_v0_x  <= 16'sd0;
            dispatch_v0_y  <= 16'sd0;
            dispatch_v0_z  <= 16'sd0;
            dispatch_v1_x  <= 16'sd0;
            dispatch_v1_y  <= 16'sd0;
            dispatch_v1_z  <= 16'sd0;
            dispatch_color <= {COLOR_W{1'b0}};
            angle_x        <= init_angle_x;
            angle_y        <= init_angle_y;
            angle_z        <= init_angle_z;
            frame_busy     <= 1'b0;
            frame_done     <= 1'b0;
        end else begin
            core_start <= {NUM_CORES{1'b0}};
            frame_done <= 1'b0;

            case (state)
                ST_IDLE: begin
                    fb_clear_we <= 1'b0;
                    if (render_trigger) begin
                        frame_busy <= 1'b1;
                        angle_x    <= angle_x + step_ax;
                        angle_y    <= angle_y + step_ay;
                        angle_z    <= angle_z + step_az;

                        if (clear_en) begin
                            fb_clear_we   <= 1'b1;
                            fb_clear_addr <= 17'd0;
                            state         <= ST_CLEAR;
                        end else if (num_edges == 5'd0) begin
                            state <= ST_WAIT_ALL;
                        end else begin
                            rom_edge_idx <= 5'd0;
                            state        <= ST_ROM_FETCH;
                        end
                    end else begin
                        frame_busy <= 1'b0;
                    end
                end

                ST_CLEAR: begin
                    if (fb_clear_addr == BANK_DEPTH[16:0] - 17'd1) begin
                        fb_clear_we <= 1'b0;
                        if (num_edges == 5'd0) begin
                            state <= ST_WAIT_ALL;
                        end else begin
                            rom_edge_idx <= 5'd0;
                            state        <= ST_ROM_FETCH;
                        end
                    end else begin
                        fb_clear_addr <= fb_clear_addr + 17'd1;
                    end
                end

                ST_ROM_FETCH: begin
                    state <= ST_DISPATCH;
                end

                ST_DISPATCH: begin
                    if (found_free) begin
                        dispatch_v0_x        <= rom_v0_x;
                        dispatch_v0_y        <= rom_v0_y;
                        dispatch_v0_z        <= rom_v0_z;
                        dispatch_v1_x        <= rom_v1_x;
                        dispatch_v1_y        <= rom_v1_y;
                        dispatch_v1_z        <= rom_v1_z;
                        dispatch_color       <= rom_edge_color;
                        core_start[free_idx] <= 1'b1;

                        if (rom_edge_idx == num_edges - 5'd1) begin
                            state <= ST_WAIT_ALL;
                        end else begin
                            rom_edge_idx <= rom_edge_idx + 5'd1;
                            state        <= ST_ROM_FETCH;
                        end
                    end
                end

                ST_WAIT_ALL: begin
                    if (core_busy_eff == {NUM_CORES{1'b0}}) begin
                        frame_busy <= 1'b0;
                        frame_done <= 1'b1;
                        state      <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
