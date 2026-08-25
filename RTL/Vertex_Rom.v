module Vertex_Rom(  
    input wire clk,
    // reset cannot be used as lines.hex is burnt into BRAM
    // core dispatcher asks for a particular line address
    input wire [5:0] model_line_addr,

    // output coordinates of vertices sent back to core dispatcher
    // core dispatcher hands it over to afree core for linear/angular transformation an draw line
    output reg signed [7:0] x1,
    output reg signed [7:0] x2,
    output reg signed [7:0] y1,
    output reg signed [7:0] y2,
    output reg signed [7:0] z1,
    output reg signed [7:0] z2);

    // position of vertices of the line 
    parameter LINE_DATA_WIDTH = 48;
    // allowing 64 line constructs
    parameter MODEL_LINE_ADDR_WIDTH = 6;

    reg [LINE_DATA_WIDTH-1:0] VERTEX_BUFFER [2**MODEL_LINE_ADDR_WIDTH - 1:0];

    initial begin: boot_model
        $readmemh("lines.hex", VERTEX_BUFFER);
    end

    always@(posedge clk)begin    
        // pushes out vertex data of requested line's
        
        address  
        {x1,x2,y1,y2,z1,z2} <= VERTEX_BUFFER[model_line_addr];
    end
endmodule 