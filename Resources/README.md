## Design Choices

### Vertex_Rom.v

* This is not the final buffer, just a collection of the lines drawn joining vertexes.
* Stored as a hex file in the BRAM of fpga, loaded in multiple clk cycles.
* converted into the x,y,z cooordinates of the original points, used to draw a line between them , each coordinate has length 8 bits(signed/ -128 to 127)
* upto 64 lines can be stored in the lines.hex, each line of the format {x1[1:0], x2[1:0], y1[1:0], y2[1:0], z1[1:0], z2[1:0]}

### Frame_buffer_unit.v

* Frame buffering unit( one of 4 in parallel), handles all the 640* 480 pixels of the vga core, in chunks of 640* 120 each.
* Dual port storage with one write clk/general fpga clk wriitng at 50 MHz , read clk at VGA standart 25 MHz.
* Uses larger chunk of the BRAM, allocating contiguous memory, so we cannot keep BUFFER as a general 2d storage array, rather it is kept as a larger linear array of storage accesing elements using y* 640 + x (x treated as lsb bits of addr, higher bits multiplied by coefficients of 512, 128 to get 640* y).
