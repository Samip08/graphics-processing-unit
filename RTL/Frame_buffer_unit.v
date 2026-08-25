module Frame_buffer_unit(
    // 50 MHz clk writing even 640*480/4 pixels , one pixel every clk is 0.001536 sec
    input wire wr_clk,
    // vga based 25 MHz clk reading one pixel each clk
    input wire rd_clk,
    input wire w_ena,
    input wire [16:0] write_addr,
    input wire [3:0] write_data,
    input wire [16:0] read_addr,
    output reg read_data
);

// One of 4 buffers so its supposed to store 640*480/4 pixels
parameter CORES = 4;
parameter BUFFER_HEIGHT = 640;
// evaluates buffer_height at compile time as 120, so doesnt cause overhead in circuit
parameter BUFFER_WIDTH = 480/CORES;  
parameter DATA_WIDTH = 4;

// reg [BUFFER_WIDTH-1:0] BUFFER [BUFFER_HEIGHT-1:0]; cannot use this BRAM is continuous data not tabular
parameter BUFFER_SIZE = BUFFER_HEIGHT * BUFFER_WIDTH;
reg [DATA_WIDTH-1:0] BUFFER [0:BUFFER_SIZE-1];

always@(posedge wr_clk)begin
    // w_ena can be made by asking for partiular core as an input in core_dispatcher and if the genvar varibable matches give that one w_ena
    if(w_ena)begin
        // iterating through BUFFER need to do y*640 +x 
        BUFFER[write_addr] <= write_data;
    end 
end 

always@(posedge rd_clk)begin
    read_data <= BUFFER[read_addr];
end
endmodule