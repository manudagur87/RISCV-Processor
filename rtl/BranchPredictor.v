`timescale 1ns / 1ps
/*
-- Description: 2-bit BHT + BTB, 2^K entries, indexed by PC[K+1:2].
--
--   Fetch  : PrTakenF = BTB hit && BHT counter says taken. PrBTAF = stored target.
--   Update : done ONE CYCLE AFTER the branch leaves E (from registered copies),
--            so the late branch outcome (TakenE) only reaches a flip-flop D pin,
--            not the write enable of the tables. Another change for 100 MHz.
--
--   Only conditional branches and jal are entered (their target PC + imm is fixed).
--   jalr is never entered, so it is never predicted.
--   The BTB tag is the full rest of the PC (PC[31:K+2]), so a hit means "this exact
--   instruction", and the stored target is always right. That is why RV.v does not
--   need to compare the predicted target in E.
*/

module BranchPredictor #(
    parameter K = 6                 // 2^K entries
)(
    input CLK,
    input RESET,
    // Fetch stage: prediction
    input [31:0] PCF,
    output PrTakenF,                
    output [31:0] PrBTAF,           
    input BranchE,                  // beq/bne/blt/bge/bltu/bgeu or jal in E (not jalr)
    input TakenE,                   
    input [31:0] PCE,               
    input [31:0] TargetE           
);

    localparam N     = 2**K;
    localparam TAG_W = 32 - K - 2;

    // Tables
    reg [1:0] BHT [0:N-1];                  // 2-bit counters (flip-flops, reset)
    reg [N-1:0] BTB_valid;                  // valid bits (flip-flops, reset)
    reg [TAG_W-1:0] BTB_tag [0:N-1];
    reg [31:0] BTB_target [0:N-1];

    // Registered copy of the branch that was in E last cycle
    reg UpdBranch;
    reg UpdTaken;
    reg [31:0] UpdPC;
    reg [31:0] UpdTarget;

    wire [K-1:0] indexF;
    wire [TAG_W-1:0] tagF;
    wire [K-1:0] indexU;
    wire [TAG_W-1:0] tagU;
    wire [1:0] counterF;
    wire [1:0] counterU;
    wire BTB_hit;

    integer i;

    assign indexF = PCF[K+1:2];
    assign tagF   = PCF[31:K+2];
    assign indexU = UpdPC[K+1:2];
    assign tagU   = UpdPC[31:K+2];

    //Prediction
    assign counterF = BHT[indexF];
    assign BTB_hit  = BTB_valid[indexF] && (BTB_tag[indexF] == tagF);
    assign PrTakenF = BTB_hit && counterF[1];
    assign PrBTAF   = BTB_target[indexF];

    initial begin
        for (i = 0; i < N; i = i + 1) begin
            BHT[i]        = 2'b01;
            BTB_tag[i]    = {TAG_W{1'b0}};
            BTB_target[i] = 32'd0;
        end
        BTB_valid = {N{1'b0}};
        UpdBranch = 1'b0; UpdTaken = 1'b0; UpdPC = 32'd0; UpdTarget = 32'd0;
    end

    //Register outcome in E
    always @(posedge CLK) begin
        if (RESET)
            UpdBranch <= 1'b0;
        else
            UpdBranch <= BranchE;
        UpdTaken  <= TakenE;
        UpdPC     <= PCE;
        UpdTarget <= TargetE;
    end

    //BHT Update
    assign counterU = BHT[indexU];

    always @(posedge CLK) begin
        if (RESET) begin
            for (i = 0; i < N; i = i + 1)
                BHT[i] <= 2'b01;            // weakly not taken
        end
        else if (UpdBranch) begin
            if (UpdTaken) begin
                if (counterU != 2'b11)
                    BHT[indexU] <= counterU + 2'b01;
            end
            else begin
                if (counterU != 2'b00)
                    BHT[indexU] <= counterU - 2'b01;
            end
        end
    end

    //BTB update
    always @(posedge CLK) begin
        if (RESET)
            BTB_valid <= {N{1'b0}};
        else if (UpdBranch && UpdTaken)
            BTB_valid[indexU] <= 1'b1;
    end

    always @(posedge CLK) begin
        if (UpdBranch && UpdTaken) begin
            BTB_tag[indexU]    <= tagU;
            BTB_target[indexU] <= UpdTarget;
        end
    end

endmodule