// extra models for the RTL simulation (the netlist uses yosys' cells_sim.v)
module BUFG (output O, input I);
    assign O = I;
endmodule
