module Clock_Divider (
    input wire clk_50MHz,
    output reg clk_25MHz
);

initial clk_25MHz = 1'b0;

always @(posedge clk_50MHz) begin
    clk_25MHz <= ~clk_25MHz;
end

endmodule