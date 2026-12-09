`timescale 1ns / 1ps
/*
-- Description: Hazard Unit (stall, flush and forwarding control)
*/

module Hazard(
    // D stage
    input [4:0] rs1D,
    input [4:0] rs2D,
    input [1:0] ALUSrcAD,
    input [1:0] ALUSrcBD,
    input [1:0] PCSD,

    // E stage
    input [4:0] rs1E,
    input [4:0] rs2E,
    input [4:0] rdE,
    input MemtoRegE,
    input MispredictE,      // branch prediction was wrong: redirect and flush
    input Busy,             // from MCycle, high while a multi-cycle operation is running

    // M stage
    input [4:0] rs2M,
    input [4:0] rdM,
    input RegWriteM,
    input MemWriteM,

    // W stage
    input [4:0] rdW,
    input RegWriteW,
    input MemtoRegW,

    // Stalls and flushes (active high: 1 means stall / flush)
    output StallF,
    output StallD,
    output StallE,
    output FlushD,
    output FlushE,

    // Forwarding selects
    output Forward1D,       // D stage: ResultW into RD1 (register file write-then-read in the same cycle)
    output Forward2D,       // D stage: ResultW into RD2
    output reg [1:0] ForwardAE, // E stage: 00 RD1E, 01 ResultW, 10 ALUResultM
    output reg [1:0] ForwardBE, // E stage: 00 RD2E, 01 ResultW, 10 ALUResultM
    output ForwardM         // M stage: ResultW into the store data
);
    wire UsesRs2D;
    wire UsesRs1D;
    wire lwStall;
    //Forwarding
    always @ (*) begin 
        if ((rs1E == rdM) & RegWriteM & (rdM != 0)) ForwardAE = 2'b10;
        else if((rs1E == rdW) & RegWriteW & (rdW != 0)) ForwardAE = 2'b01;
        else ForwardAE = 2'b00;

        if ((rs2E == rdM) & RegWriteM & (rdM != 0)) ForwardBE = 2'b10;
        else if((rs2E == rdW) & RegWriteW & (rdW != 0)) ForwardBE = 2'b01;
        else ForwardBE = 2'b00;
    end

    assign ForwardM = (rs2M == rdW) & MemWriteM & MemtoRegW & (rdW != 0);

    assign Forward1D = (rs1D == rdW) & RegWriteW & (rdW != 0);
    assign Forward2D = (rs2D == rdW) & RegWriteW & (rdW != 0);

    // Stall and Flush
    assign UsesRs1D = ~(ALUSrcAD[0]&~PCSD[0]);
    assign UsesRs2D = ~ALUSrcBD[0];
    assign lwStall = (((rs1D == rdE) & UsesRs1D) | ((rs2D == rdE) & UsesRs2D)) & MemtoRegE & (rdE != 0);

    assign StallF = lwStall | Busy;
    assign StallD = lwStall | Busy;
    assign StallE = Busy;
    assign FlushE = lwStall | MispredictE;
    assign FlushD = MispredictE;

    // assign StallF    = 1'b0;
    // assign StallD    = 1'b0;
    // assign StallE    = 1'b0;
    // assign FlushD    = 1'b0;
    // assign FlushE    = 1'b0;
    // assign Forward1D = 1'b0;
    // assign Forward2D = 1'b0;
    // assign ForwardAE = 2'b00;
    // assign ForwardBE = 2'b00;
    // assign ForwardM  = 1'b0;

endmodule