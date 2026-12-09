`timescale 1ns / 1ps
/*
----------------------------------------------------------------------------------
-- Company: NUS	
-- Engineer: (c) Rajesh Panicker  
-- 
-- Create Date: 09/22/2020 06:49:10 PM
-- Module Name: ALU
-- Project Name: CG3207 Project
-- Target Devices: Nexys 4 / Basys 3
-- Tool Versions: Vivado 2019.2
-- Description: RISC-V Processor ALU Module
-- 
-- Dependencies: NIL
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments: Interface and implementation can be modified.
-- 
----------------------------------------------------------------------------------

----------------------------------------------------------------------------------
--	License terms :
--	You are free to use this code as long as you
--		(i) DO NOT post it on any public repository;
--		(ii) use it only for educational purposes;
--		(iii) accept the responsibility to ensure that your implementation does not violate anyone's intellectual property.
--		(iv) accept that the program is provided "as is" without warranty of any kind or assurance regarding its suitability for any particular purpose;
--		(v) send an email to rajesh<dot>panicker<at>ieee.org briefly mentioning its use (except when used for the course CG3207 at the National University of Singapore);
--		(vi) retain this notice in this file as well as any files derived from this.
----------------------------------------------------------------------------------
*/

module ALU(
	input [31:0] Src_A,
	input [31:0] Src_B,
	input [3:0] ALUControl, // 0000 for add, 0001 for sub, 1110 for and, 1100 for or, 0010 for sll, 1010 for srl, 1011 for sra.
	output reg [31:0] ALUResult
	);

	localparam ALU_ADD = 4'b0000;
	localparam ALU_SUB = 4'b0001;
	localparam ALU_AND = 4'b1110;
	localparam ALU_OR  = 4'b1100;
	localparam ALU_SLL = 4'b0010;
	localparam ALU_SRL = 4'b1010;
	localparam ALU_SRA = 4'b1011;
	localparam ALU_XOR = 4'b1000;
	localparam ALU_SLT = 4'b0100;
	localparam ALU_SLTU = 4'b0110;
    
	// Shifter signals
	wire [1:0] Sh ;
	wire [4:0] Shamt5 ;
	wire [31:0] ShIn ;
	wire [31:0] ShOut ;
	
	// Other signals
	wire [32:0] S_wider ;
	reg [32:0] Src_A_comp ;
	reg [32:0] Src_B_comp ;
	reg [32:0] C_0 ;
	wire V; 	// overflow of the subtraction, used by slt
				// Hint: We need to care about V only for subtraction
	
	assign S_wider = Src_A_comp + Src_B_comp + C_0 ;
	
	always@(*) begin
        // default values; help avoid latches
		C_0 = 0 ; 
		Src_A_comp = {1'b0, Src_A} ;
		Src_B_comp = {1'b0, Src_B} ;
    
		case(ALUControl)
			ALU_ADD: ALUResult = S_wider[31:0];   
	        ALU_SUB: begin
				C_0[0] = 1 ;  
				Src_B_comp = {1'b0, ~ Src_B} ;
				ALUResult = S_wider[31:0] ;
			end
	        ALU_AND: ALUResult = Src_A & Src_B;
	        ALU_OR: ALUResult = Src_A | Src_B ;
	        ALU_SLL, ALU_SRL, ALU_SRA: ALUResult = ShOut;
			ALU_XOR: ALUResult = Src_A ^ Src_B ;
			ALU_SLT: begin
				C_0[0] = 1;
            	Src_B_comp = {1'b0, ~Src_B};
            	ALUResult = {31'b0, S_wider[31] ^ V};
			end
			ALU_SLTU: begin
				C_0[0] = 1;
    			Src_B_comp = {1'b0, ~Src_B};
    			ALUResult = {31'b0, ~S_wider[32]};
			end
			default: ALUResult = 32'bx;
	        endcase
	    end
      
				assign V = (Src_A[31] ^ Src_B[31]) & (Src_A[31] ^ S_wider[31]);
    
	 	    
    
	// todo: make shifter connections here
	// Sh signals can be derived directly from the appropriate ALUControl bits
	assign Sh = {ALUControl[3], ALUControl[0]};
	assign Shamt5 = Src_B[4:0];
	assign ShIn = Src_A;
    
    
	// Instantiate Shifter        
	Shifter Shifter1(
                Sh,
        	Shamt5,
        	ShIn,
        	ShOut
        );
     
endmodule
