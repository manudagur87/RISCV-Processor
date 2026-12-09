`timescale 1ns / 1ps
/*
Description: Dedicated branch comparator. Produces the same {eq, lt, ltu} flags that
--              PC_Logic takes from the ALU, but straight from the two operands, so the
--              branch decision does not wait for the ALU subtract, result mux and zero detect.
*/

module BranchComp(
    input [31:0] A,         // rs1 value
    input [31:0] B,         // rs2 value
    output [2:0] Flags      // {eq, lt, ltu}
);
    wire [32:0] S_wider;
    wire [32:0] Src_A_comp ;
	wire [32:0] Src_B_comp ;
    wire [31:0] Result;

    assign S_wider = Src_A_comp + Src_B_comp + 1 ;
    assign Src_A_comp = {1'b0, A};
    assign Src_B_comp = {1'b0, ~B};

    assign Result = S_wider[31:0];

    assign Flags = {(A==B), (Result[31]^((A[31] ^ B[31]) & (A[31] ^ S_wider[31]))), ~S_wider[32]};

endmodule
