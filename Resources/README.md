## Design Choices

### Vertex_Rom.v

* This is not the final buffer, just a collection of the lines drawn joining vertexes.
* Stored as a hex file in the BRAM of fpga, loaded in multiple clk cycles.
* converted into the x,y,z cooordinates of the original points, used to draw a line between them , each coordinate has length 8 bits(signed/ -128 to 127)
* upto 64 lines can be stored in the lines.hex, each line of the format {x1[1:0], x2[1:0], y1[1:0], y2[1:0], z1[1:0], z2[1:0]}