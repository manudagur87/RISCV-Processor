`timescale 1ns / 1ps
/*
----------------------------------------------------------------------------------
-- Company: NUS	
-- Engineer: (c) Rajesh Panicker  
-- 
-- Create Date: 09/22/2020 06:49:10 PM
-- Module Name: RV
-- Project Name: CG3207 Project
-- Target Devices: Nexys 4 / Basys 3
-- Tool Versions: Vivado 2019.2
-- Description: RISC-V Processor Module
-- 
-- Dependencies: NIL
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments: The interface SHOULD NOT be modified (except making output reg) unless you modify Wrapper.v/vhd too. 
                        The implementation can be modified.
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

// Change wire to reg if assigned inside a procedural (always) block. However, where it is easy enough, use assign instead of always.
// A 2-1 multiplexing can be done easily using an assign with a ternary operator
// For multiplexing with number of inputs > 2, a case construct within an always block is a natural fit. DO NOT to use nested ternary assignment operator as it hampers the readability of your code.


module RV #(
    parameter PC_INIT = 32'h00400000
)(
    input CLK,
    input RESET,
    //input Interrupt,      // for optional future use.
    input [31:0] InstrF,
    input [31:0] ReadData_in,       // Name mangled to support lb/lbu/lh/lhu
    output MemRead,
    output reg [3:0] MemWrite_out,		// Column-wise write enable to support sb/sw. Each column is a byte.
    output [31:0] PCF,
    output [31:0] ALUResult,
    output reg [31:0] WriteData_out,		// Name mangled to support sb/sw
    input BPEnable                  // 1: use branch prediction, 0: static not-taken (demo switch)
);
    
    // Please read Lab 4 Enhancement: Implementing additional instructions on how to support lb/lbu/lh/lhu/sb/sh
        
    //RV Signals
    reg [2:0] SizeSelM;    //to support lb/lbu/lh/lhu/sb/sh
    reg [2:0] SizeSelW;

    // The signals that are commented out (except CLK) will need to be uncommented and attached a stage suffix for pipelining,
    //  except if the connection is within the same stage.
 
    // RegFile signals
    //wire CLK ;
    // WE is RegWriteW and WD is ResultW (declared in the W stage block below)
    wire [4:0] rs1D ;
    wire [4:0] rs2D ;
    wire [4:0] rdD ;
    wire [31:0] RD1D ;
    wire [31:0] RD2D ;
    
    // Extend Module signals
    wire [2:0] ImmSrc ;
    wire [24:0] InstrImm ;
    wire [31:0] ExtImmD ;
    
    // Decoder signals
    wire [6:0] Opcode ;
    wire [2:0] Funct3D ;
    wire [6:0] Funct7 ;
    wire [1:0] PCSD ;
    wire RegWriteD ;
    wire MemWriteD ;
    wire MemtoRegD ;
    wire [1:0] ALUSrcAD ;
    wire [1:0] ALUSrcBD ;
    wire [3:0] ALUControlD ;
    wire [2:0] MCycleOpD;
    wire StartD;
    wire Res2D;
 
    // PC_Logic signals
    //wire [1:0] PCS //comes from the Decoder
    //wire [2:0] Funct3; //comes from the Decoder
    //wire [2:0] BranchFlags; //comes from BranchComp
    // PCSrcE is declared in the E stage block below
      
    // ALU signals
    reg [31:0] SrcA ;
    reg [31:0] SrcB ;
    //wire [3:0] ALUControl ; //comes from Decoder
    //wire [31:0] ALUResult ; //goes as output of RV
    wire [2:0] BranchFlags ;    // {eq, lt, ltu} from BranchComp, consumed by PC_Logic in the same stage
    
    // ProgramCounter signals
    //wire CLK ;
    //wire RESET ;
    wire WE_PC ;    
    reg [31:0] PC_IN ;
    //wire [31:0] PC ; 
 
    //MCycle signals
    wire [31:0] Result1;
    wire [31:0] Result2;
    wire Busy;
        
    // Other internal signals here
    wire [31:0] PC_Offset ;
    wire [31:0] PC_Base ;
 
    // ---- Pipeline signals (from the "Complete Hazard Circuitry" slide) ----
 
    // D stage (F/D register)
    reg [31:0] InstrD;
    reg [31:0] PCD;
    reg PrTakenD;              // branch prediction made for this instruction in F
 
    // E stage (D/E register)
    reg RegWriteE;
    reg MemtoRegE;
    reg MemWriteE;
    reg [3:0] ALUControlE;
    reg [1:0] ALUSrcAE;
    reg [1:0] ALUSrcBE;
    reg [1:0] PCSE;
    reg [2:0] Funct3E;
    reg [2:0] MCycleOpE;
    reg StartE;
    reg Res2E;
    reg PrTakenE;
    reg [31:0] RD1E;
    reg [31:0] RD2E;
    reg [31:0] ExtImmE;
    reg [31:0] PCE;
    reg [4:0] rdE;
    reg [4:0] rs1E;
    reg [4:0] rs2E;
 
    // E stage combinational
    // Output of the forwarding muxes: RD1E/RD2E when there is no hazard (Forward = 00),
    // otherwise the newer value from M (ALUResultM) or W (ResultW). Always the correct rs1/rs2 value.
    reg [31:0] RD1FwdE;        // rs1 value (jalr base, ALU SrcA, BranchComp A)
    reg [31:0] RD2FwdE;        // rs2 value (ALU SrcB, BranchComp B, store data -> WriteDataM)
    wire [31:0] ALUResultE;
    wire [1:0] PCSrcE;
 
    // M stage (E/M register)
    reg RegWriteM;
    reg MemtoRegM;
    reg MemWriteM;
    reg [31:0] ALUResultM;
    reg [31:0] WriteDataM;
    reg [4:0] rdM;
    reg [4:0] rs2M;
 
    // W stage (M/W register)
    reg RegWriteW;
    reg MemtoRegW;
    reg [31:0] ALUResultW;
    // Two copies of rdW so that the fanout is split, another change for 100 MHz
    (* DONT_TOUCH = "true" *) reg [4:0] rdW;
    (* DONT_TOUCH = "true" *) reg [4:0] rdW_Haz;
    reg [31:0] ReadDataW;      // comes from ReadData_in (synchronous read in the Wrapper)
    wire [31:0] ResultW;
 
    // Hazard unit outputs
    wire StallF;
    wire StallD;
    wire StallE;
    wire FlushD;
    wire FlushE;
    wire Forward1D;
    wire Forward2D;
    wire [1:0] ForwardAE;
    wire [1:0] ForwardBE;
    wire ForwardM;
 
    // Branch prediction signals (2-bit BHT + BTB)
    wire PrTakenBP;            // F: what the predictor says
    wire PrTakenF;             // F: predicted taken (only if prediction is enabled)
    wire [31:0] PrBTAF;        // F: predicted target
    reg [31:0] PrPCF;          // F: predicted next PC
    wire BranchE;              // E: branch or jal (the ones the predictor learns)
    wire TakenE;               // E: really taken (any branch / jal / jalr)
    wire MispredictE;          // E: prediction was wrong -> redirect, flush D and E
    wire [31:0] PCPlus4E;      // E: PCE + 4
    reg [31:0] FixPCE;         // E: where to go if the prediction was wrong
 
    // Power-up values so that nothing is X before the first clock edge. RESET (below) clears the control signals afterwards.
    initial begin
        InstrD = 32'h00000013; //addi x0, x0, 0
        PCD = 0;
        PrTakenD = 0;
 
        RegWriteE = 0; MemtoRegE = 0; MemWriteE = 0;
        ALUControlE = 0; ALUSrcAE = 0; ALUSrcBE = 0;
        PCSE = 0; Funct3E = 0; MCycleOpE = 0; StartE = 0; Res2E = 0; PrTakenE = 0;
        RD1E = 0; RD2E = 0; ExtImmE = 0; PCE = 0;
        rdE = 0; rs1E = 0; rs2E = 0;
 
        RegWriteM = 0; MemtoRegM = 0; MemWriteM = 0;
        ALUResultM = 0; WriteDataM = 0; rdM = 0; rs2M = 0;
 
        RegWriteW = 0; MemtoRegW = 0; ALUResultW = 0; rdW = 0; rdW_Haz = 0;
        SizeSelM = 3'b010; SizeSelW = 3'b010;
    end
 
    always @ (posedge CLK) begin
        if(RESET || FlushD)begin
            InstrD  <= 32'h00000013; //addi x0, x0, 0
            PCD <= 0;
            PrTakenD <= 1'b0;
        end else if(StallD) begin 
            InstrD  <= InstrD;
            PCD <= PCD;
            PrTakenD <= PrTakenD;
        end else begin 
            InstrD  <= InstrF;
            PCD <= PCF;
            PrTakenD <= PrTakenF;
        end
    end
 
    //changed when making it 100MHz
    always @ (posedge CLK) begin 
        if(RESET || FlushE)begin
            RegWriteE   <= 1'b0;
            MemWriteE   <= 1'b0;
            MemtoRegE   <= 1'b0;
            PCSE <= 1'b0;
            StartE <= 1'b0;
            PrTakenE <= 1'b0;
        end else if (StallE) begin
            RegWriteE   <= RegWriteE;
            MemtoRegE   <= MemtoRegE;
            MemWriteE   <= MemWriteE;
            PCSE        <= PCSE;
            StartE      <= StartE;
            PrTakenE    <= PrTakenE;
 
        end else begin
            RegWriteE   <= RegWriteD;
            MemtoRegE   <= MemtoRegD;
            MemWriteE   <= MemWriteD;
            PCSE        <= PCSD;
            StartE      <= StartD;
            PrTakenE    <= PrTakenD;
        end
 
        if (StallE) begin
            ALUControlE <= ALUControlE;
            ALUSrcAE    <= ALUSrcAE;
            ALUSrcBE    <= ALUSrcBE;
            Funct3E     <= Funct3E;
            MCycleOpE   <= MCycleOpE;
            RD1E        <= RD1E;
            RD2E        <= RD2E;
            ExtImmE     <= ExtImmE;
            PCE         <= PCE;
            rdE         <= rdE;
            rs1E        <= rs1E;
            rs2E        <= rs2E;
            Res2E       <= Res2E;
 
        end else begin
            ALUControlE <= ALUControlD;
            ALUSrcAE    <= ALUSrcAD;
            ALUSrcBE    <= ALUSrcBD;
            Funct3E     <= Funct3D;
            MCycleOpE   <= MCycleOpD;
            if(Forward1D)
                RD1E        <= ResultW;
            else
                RD1E <= RD1D;
            if(Forward2D)
                RD2E <= ResultW;
            else
                RD2E        <= RD2D;
            ExtImmE     <= ExtImmD;
            PCE         <= PCD;
            rdE         <= rdD;
            rs1E        <= rs1D;
            rs2E        <= rs2D;
            Res2E       <= Res2D;
        end
    end
 
    always @ (posedge CLK) begin
        if(RESET) begin
            RegWriteM   <= 1'b0;
            MemtoRegM   <= 1'b0;
            MemWriteM   <= 1'b0;
        end else begin
            RegWriteM   <= RegWriteE;
            MemtoRegM   <= MemtoRegE;
            MemWriteM   <= MemWriteE;
        end
        if(Res2E)
            ALUResultM  <= Result2;
        else if(StartE)
            ALUResultM  <= Result1;
        else
            ALUResultM <= ALUResultE;
        SizeSelM <= Funct3E;
        WriteDataM  <= RD2FwdE;
        rdM         <= rdE;
        rs2M <= rs2E;
    end
 
    always @ (posedge CLK) begin 
        if(RESET) begin
            RegWriteW <= 1'b0;
            MemtoRegW <= 1'b0;
        end else begin
            RegWriteW <= RegWriteM;
            MemtoRegW <= MemtoRegM;
        end
        ALUResultW <= ALUResultM;
        SizeSelW <= SizeSelM;
        rdW <= rdM;
        rdW_Haz <= rdM;
    end
 
    assign ALUResult = ALUResultM;
    //assign ReadDataW = ReadData_in; //since we clock it in Wrapper, it arrives in the W stage
    always @(*) begin
        ReadDataW = 32'd0;
        case (SizeSelW)
            3'b000: begin
                case (ALUResultW[1:0])
                    2'b00: ReadDataW = {{24{ReadData_in[7]}}, ReadData_in[7:0]};
                    2'b01: ReadDataW = {{24{ReadData_in[15]}}, ReadData_in[15:8]};
                    2'b10: ReadDataW = {{24{ReadData_in[23]}}, ReadData_in[23:16]};
                    2'b11: ReadDataW = {{24{ReadData_in[31]}}, ReadData_in[31:24]};
                endcase
            end
            3'b001: begin
                case (ALUResultW[1:0])
                    2'b00: ReadDataW = {{16{ReadData_in[15]}}, ReadData_in[15:0]};
                    2'b10: ReadDataW = {{16{ReadData_in[31]}}, ReadData_in[31:16]};
                endcase
            end
            3'b010: ReadDataW = ReadData_in;
            3'b100: begin
                case (ALUResultW[1:0])
                    2'b00: ReadDataW = {24'b0, ReadData_in[7:0]};
                    2'b01: ReadDataW = {24'b0, ReadData_in[15:8]};
                    2'b10: ReadDataW = {24'b0, ReadData_in[23:16]};
                    2'b11: ReadDataW = {24'b0, ReadData_in[31:24]};
                endcase                
            end
            3'b101: begin
                case (ALUResultW[1:0])
                    2'b00: ReadDataW = {16'b0, ReadData_in[15:0]};
                    2'b10: ReadDataW = {16'b0, ReadData_in[31:16]};
                endcase
            end
        endcase
    end
    assign MemRead = MemtoRegM; // This is needed for the proper functionality of some devices such as UART CONSOLE
    assign WE_PC = !StallF ;  // Will need to control it for multi-cycle operations (Multiplication, Division) and/or Pipelining with hazard hardware.
 
    //assign ReadData = ReadData_in;       // Change datapath as appropriate if supporting lb/lbu/lh/lhu
    //assign WriteData_out = (ForwardM) ? ResultW : WriteDataM;    // Change datapath as appropriate if supporting sb/sh
    //assign MemWrite_out = {4{MemWriteM}}; // Change datapath as appropriate if supporting sb/sh
    always @(*) begin
        MemWrite_out = 4'b0000;
        WriteData_out = 32'h0;
        case (SizeSelM[1:0])
            2'b00: begin
                WriteData_out = (ForwardM) ? {4{ResultW[7:0]}} : {4{WriteDataM[7:0]}};
                case (ALUResultM[1:0])
                    2'b00: MemWrite_out = {3'b000, MemWriteM};
                    2'b01: MemWrite_out = {2'b00, MemWriteM, 1'b0};
                    2'b10: MemWrite_out = {1'b0, MemWriteM, 2'b00};
                    2'b11: MemWrite_out = {MemWriteM, 3'b000};
                endcase
            end
            2'b01: begin
                WriteData_out = (ForwardM) ? {2{ResultW[15:0]}} : {2{WriteDataM[15:0]}};
                case (ALUResultM[1:0])
                    2'b00: MemWrite_out = {2'b00, {2{MemWriteM}}};
                    2'b10: MemWrite_out = {{2{MemWriteM}}, 2'b00};
                endcase
            end
            2'b10: begin
                WriteData_out = (ForwardM) ? ResultW : WriteDataM;
                MemWrite_out = {4{MemWriteM}};
            end
        endcase
    end
    //assign SizeSelM = 3'b010;             // Change this to be generated by the Decoder (control) as appropriate if 
                                         // supporting lb/sb/lbu/lh/sh/lhu/lw/sw. Hint: funct3
 
    // todo: other datapath connections here
    assign Opcode = InstrD[6:0];
    assign Funct3D = InstrD[14:12];
    assign Funct7 = InstrD[31:25];
    assign InstrImm = InstrD[31:7];
 
    assign rdD = InstrD[11:7];
    assign rs1D  = InstrD[19:15];
    assign rs2D  = InstrD[24:20];
 
    assign ResultW = (MemtoRegW) ? ReadDataW : ALUResultW;
 
    always @(*) begin
        case (ForwardAE)
            2'b00: RD1FwdE = RD1E;
            2'b01: RD1FwdE = ResultW;
            2'b10: RD1FwdE = ALUResultM;
            default: RD1FwdE = RD1E;
        endcase
    end
 
    always @(*) begin
        case (ALUSrcAE)
            2'b00: SrcA = RD1FwdE;
            2'b01: SrcA = 32'd0;
            2'b11: SrcA = PCE;
            default: SrcA = 32'd0;
        endcase
    end
 
    always @(*) begin
        case (ForwardBE)
            2'b00: RD2FwdE = RD2E;
            2'b01: RD2FwdE = ResultW;
            2'b10: RD2FwdE = ALUResultM;
            default: RD2FwdE = RD2E;
        endcase
    end
 
    always @(*) begin
        case (ALUSrcBE)
         2'b00: SrcB = RD2FwdE;
         2'b01: SrcB = 32'd4;
         2'b11: SrcB = ExtImmE;
        default: SrcB = 32'd0;
        endcase
    end
    
    //Changed when making it 100MHz
    wire [31:0] NormalPC;
    wire [31:0] branchjalPC;
    wire [31:0] jalrPC;
    assign NormalPC = PCF + 32'd4;
    assign branchjalPC = PCE + ExtImmE;
    assign jalrPC = RD1FwdE + ExtImmE;
 
    // ---- Branch prediction (2-bit BHT + BTB) ----
    // Demo switch: with BPEnable = 0 nothing is ever predicted taken, so the CPU behaves
    // exactly like static not-taken (MispredictE = TakenE, FixPCE = the branch/jump target).
    assign PrTakenF = PrTakenBP & BPEnable;
 
    // F: follow the prediction
    always @ (*) begin
        if (PrTakenF)
            PrPCF = PrBTAF;
        else
            PrPCF = NormalPC;
    end
 
    // E: was the prediction right?
    // A BTB hit always has the right target (full tag, only branch/jal stored), so only the
    // direction can be wrong. jalr is never predicted, so it always redirects.
    assign PCPlus4E    = PCE + 32'd4;
    assign BranchE     = (PCSE == 2'b01) | (PCSE == 2'b10);    // conditional branch or jal
    assign TakenE      = PCSrcE[0] | PCSrcE[1];
    assign MispredictE = (TakenE != PrTakenE);
 
    // Where to go if wrong. Does not wait for the branch decision (timing):
    // predicted taken -> the only possible mistake is "not taken" -> PC+4.
    // predicted not taken -> the only possible mistake is "taken" -> the target.
    always @ (*) begin
        if (PCSE == 2'b11)
            FixPCE = jalrPC;
        else if (PrTakenE)
            FixPCE = PCPlus4E;
        else
            FixPCE = branchjalPC;
    end
 
    always @ (*) begin
        if (MispredictE)
            PC_IN = FixPCE;
        else
            PC_IN = PrPCF;
    end
 
	
    // Instantiate RegFile
    RegFile RegFile1( 
                    CLK,
                    RegWriteW,
                    rs1D,
                    rs2D,
                    rdW,
                    ResultW,
                    RD1D,
                    RD2D     
                );
                
     // Instantiate Extend Module
    Extend Extend1(
                    ImmSrc,
                    InstrImm,
                    ExtImmD
                );
                
    // Instantiate Decoder
    Decoder Decoder1(
                    Opcode,
                    Funct3D,
                    Funct7,
                    PCSD,
                    RegWriteD,
                    MemWriteD,
                    MemtoRegD,
                    ALUSrcAD,
                    ALUSrcBD,
                    ImmSrc,
                    ALUControlD,
                    MCycleOpD,
                    StartD,
                    Res2D
                );
                
    // Instantiate PC_Logic
	PC_Logic PC_Logic1(
                    PCSE,
                    Funct3E,
                    BranchFlags,
                    PCSrcE
		);
                
    // Instantiate ALU        
    ALU ALU1(
                    SrcA,
                    SrcB,
                    ALUControlE,
                    ALUResultE
                );                
    
    // Instantiate ProgramCounter    
    ProgramCounter #(.PC_INIT(PC_INIT)) ProgramCounter1(
                    CLK,
                    RESET,
                    WE_PC,    
                    PC_IN,
                    PCF
                );      
 
    // output declaration of module MCycle
    
    MCycle #(
        .width 	(32  ))
    MCycle1(
        .CLK      	(CLK       ),
        .RESET    	(RESET     ),
        .Start    	(StartE     ),
        .MCycleOp 	(MCycleOpE  ),
        .Operand1 	(SrcA  ),
        .Operand2 	(SrcB  ),
        .Result1  	(Result1   ),
        .Result2  	(Result2   ),
        .Busy     	(Busy      )
    );
                       
    // Instantiate branch comparator, another cahnge for 100MHz
    BranchComp BranchComp1(
        .A      (RD1FwdE     ),
        .B      (RD2FwdE  ),
        .Flags  (BranchFlags )
    );
 
    // Instantiate branch predictor (2-bit BHT + BTB)
    BranchPredictor #(.K(6)) BranchPredictor1(
        .CLK        (CLK         ),
        .RESET      (RESET       ),
        .PCF        (PCF         ),
        .PrTakenF   (PrTakenBP   ),
        .PrBTAF     (PrBTAF      ),
        .BranchE    (BranchE     ),
        .TakenE     (TakenE      ),
        .PCE        (PCE         ),
        .TargetE    (branchjalPC )
    );
 
    // Instantiate Hazard unit
    Hazard Hazard1(
        .rs1D       (rs1D       ),
        .rs2D       (rs2D       ),
        .ALUSrcAD   (ALUSrcAD   ),
        .ALUSrcBD   (ALUSrcBD   ),
        .PCSD       (PCSD       ),
        .rs1E       (rs1E       ),
        .rs2E       (rs2E       ),
        .rdE        (rdE        ),
        .MemtoRegE  (MemtoRegE  ),
        .MispredictE(MispredictE),
        .Busy       (Busy       ),
        .rs2M       (rs2M       ),
        .rdM        (rdM        ),
        .RegWriteM  (RegWriteM  ),
        .MemWriteM  (MemWriteM  ),
        .rdW        (rdW_Haz    ),
        .RegWriteW  (RegWriteW  ),
        .MemtoRegW  (MemtoRegW  ),
        .StallF     (StallF     ),
        .StallD     (StallD     ),
        .StallE     (StallE     ),
        .FlushD     (FlushD     ),
        .FlushE     (FlushE     ),
        .Forward1D  (Forward1D  ),
        .Forward2D  (Forward2D  ),
        .ForwardAE  (ForwardAE  ),
        .ForwardBE  (ForwardBE  ),
        .ForwardM   (ForwardM   )
    );
 
endmodule