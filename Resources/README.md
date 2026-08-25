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
* applied 4 bit value this will be used for a quantized shading module mapping 4 bit value to an 8 bit 0-255 for vga writes.

### Vga_core.v

* vga core buildup of activer region 640 x 480(4 banks of 640 x 120), frame buffers are accessed one by one, they carry values of the format 4k+i as 0,4,8...  1,5,9... 2,6,10... 3,7,11...
* iterates through whole region of 800 x 524 (subregion active 640 x 480 offset 0x0) row 0 0->639 active region bits then 640->800 blank , then goes to row 2 till row 0->524.
* quantized shading scheme, with 4 bit value from frame buffers being shifted for 0-255 value done to adjust for the brams specs

### Clock_divider.v

* using pll is better as even the onboard clk of fpga might not guarentee a specific 50MHz and using a ff pattern to reduce it down might induce phase delays in the 25MHz clk, can be done however using a quartus premade pll module might be better