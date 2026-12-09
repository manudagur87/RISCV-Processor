`timescale 1ns / 1ps
// Branch prediction demo testbench for demo_sudoku.asm (AA_IROM.mem / AA_DMEM.mem must be
// assembled from it).
//
// Runs the easy preset (DIP[1:0] = 0, 37,652 trials, about 2.5M cycles) twice from a fresh reset:
//   1. branch prediction ON  (BPEnable = 1)
//   2. branch prediction OFF (BPEnable = 0, static not-taken)
// Each run is started with BTNC. The run PASSES if the program's UART report contains the
// correct solved board plus the exact trial and backtrack counts. The cycle count printed is
// the one the program itself reads from the cycle counter around the solve.
//
// BPEnable is driven here with a force on dut.RV1.BPEnable, so this works however (or whether)
// the Wrapper wires the switch. If the Wrapper exposes it as a port, drive that instead.
//
// NOTE: to use a bigger preset, change DIP, EXP/EXP_LEN and the timeout (sudoku_ref.py has the
// expected boards and counts). Heavy (preset 3) is about 220-300 million cycles per run.
// The AI-assistance declaration for this file: developed with assistance from
// Claude (Anthropic). The student reviewed and understands the generated code.

module test_Wrapper_sudoku_bp;

	reg  [15:0] DIP = 0;
	reg  [2:0]  PB = 0;
	wire [7:0]  LED_OUT;
	wire [6:0]  LED_PC;
	wire [31:0] SEVENSEGHEX;
	wire [7:0]  UART_TX;
	reg         UART_TX_ready = 1;
	wire        UART_TX_valid;
	reg  [7:0]  UART_RX = 0;
	reg         UART_RX_valid = 0;
	wire        UART_RX_ack;
	wire        OLED_Write;
	wire [6:0]  OLED_Col;
	wire [5:0]  OLED_Row;
	wire [23:0] OLED_Data;
	reg  [31:0] ACCEL_Data = 0;
	reg         ACCEL_DReady = 0;
	reg         RESET = 0;
	reg         CLK = 0;

	reg bp_en = 1;

	Wrapper dut(
		.DIP(DIP), .PB(PB), .LED_OUT(LED_OUT), .LED_PC(LED_PC), .SEVENSEGHEX(SEVENSEGHEX),
		.UART_TX(UART_TX), .UART_TX_ready(UART_TX_ready), .UART_TX_valid(UART_TX_valid),
		.UART_RX(UART_RX), .UART_RX_valid(UART_RX_valid), .UART_RX_ack(UART_RX_ack),
		.OLED_Write(OLED_Write), .OLED_Col(OLED_Col), .OLED_Row(OLED_Row), .OLED_Data(OLED_Data),
		.ACCEL_Data(ACCEL_Data), .ACCEL_DReady(ACCEL_DReady), .RESET(RESET), .CLK(CLK)
	);

	initial force dut.RV1.BPEnable = bp_en;   // continuous: follows bp_en

	// ------------------------------------------------------------
	// Expected report for the easy preset (from sudoku_ref.py)
	// ------------------------------------------------------------
	localparam EXP_LEN = 243;
	localparam [8*EXP_LEN-1:0] EXP = {
		"SOLVED\015\012",
		"5 3 4  6 7 8  9 1 2 \015\012",
		"6 7 2  1 9 5  3 4 8 \015\012",
		"1 9 8  3 4 2  5 6 7 \015\012",
		"\015\012",
		"8 5 9  7 6 1  4 2 3 \015\012",
		"4 2 6  8 5 3  7 9 1 \015\012",
		"7 1 3  9 2 4  8 5 6 \015\012",
		"\015\012",
		"9 6 1  5 3 7  2 8 4 \015\012",
		"2 8 7  4 1 9  6 3 5 \015\012",
		"3 4 5  2 8 6  1 7 9 \015\012",
		"Trials: 37652\015\012",
		"Backtracks: 4157\015\012"
	};

	// ------------------------------------------------------------
	// UART TX capture
	// ------------------------------------------------------------
	localparam TXBUF = 2048;
	reg [7:0] txbuf [0:TXBUF-1];
	integer txlen = 0;
	integer prompt_cnt = 0;        // counts "clear\r\n", the end of the program's prompt line
	reg [55:0] last7 = 0;

	always @(posedge CLK) begin
		if (UART_TX_valid) begin
			if (txlen < TXBUF) txbuf[txlen] = UART_TX;
			txlen = txlen + 1;
			last7 = {last7[47:0], UART_TX};
			if (last7 == "clear\015\012") prompt_cnt = prompt_cnt + 1;
		end
	end

	// ------------------------------------------------------------
	// One run: reset, set the predictor mode, press BTNC, wait for the report, check it
	// ------------------------------------------------------------
	localparam BOOT_TIMEOUT = 2000000;
	localparam RUN_TIMEOUT  = 20000000;

	reg     result_pass;
	integer result_cycles;

	integer cyc, i, j, start, cpos;
	reg [47:0] w6;
	reg [63:0] w8;
	reg        found, mismatch;

	task run_mode;
		input bp;
		begin
			result_pass = 0;
			result_cycles = 0;
			bp_en = bp;
			DIP = 16'd0;                       // preset 0 = easy
			txlen = 0; prompt_cnt = 0;
			RESET = 1; repeat (5) @(posedge CLK); RESET = 0;

			cyc = 0;                           // boot banner + prompt
			while (prompt_cnt < 1 && cyc < BOOT_TIMEOUT) begin @(posedge CLK); cyc = cyc + 1; end

			if (prompt_cnt < 1)
				$display("  no boot prompt seen");
			else begin
				txlen = 0; prompt_cnt = 0;
				PB = 3'b010;                   // BTNC: load DIP preset and solve
				repeat (200) @(posedge CLK);
				PB = 3'b000;

				cyc = 0;
				while (prompt_cnt < 1 && cyc < RUN_TIMEOUT) begin @(posedge CLK); cyc = cyc + 1; end
				#1;

				if (prompt_cnt < 1)
					$display("  timed out after %0d cycles", cyc);
				else begin
					// locate "SOLVED" and compare the whole expected report
					found = 0; start = 0;
					for (i = 0; i + 6 <= txlen && !found; i = i + 1) begin
						w6 = {txbuf[i], txbuf[i+1], txbuf[i+2], txbuf[i+3], txbuf[i+4], txbuf[i+5]};
						if (w6 == "SOLVED") begin found = 1; start = i; end
					end
					mismatch = !found;
					if (found && start + EXP_LEN > txlen) mismatch = 1;
					if (!mismatch)
						for (j = 0; j < EXP_LEN; j = j + 1)
							if (txbuf[start + j] !== EXP[8*(EXP_LEN-1-j) +: 8]) mismatch = 1;
					result_pass = !mismatch;

					// parse "Cycles: <n>" as reported by the program
					found = 0;
					for (i = 0; i + 8 <= txlen && !found; i = i + 1) begin
						w8 = {txbuf[i], txbuf[i+1], txbuf[i+2], txbuf[i+3],
						      txbuf[i+4], txbuf[i+5], txbuf[i+6], txbuf[i+7]};
						if (w8 == "Cycles: ") begin
							found = 1;
							cpos = i + 8;
							while (cpos < txlen && txbuf[cpos] >= "0" && txbuf[cpos] <= "9") begin
								result_cycles = result_cycles * 10 + (txbuf[cpos] - "0");
								cpos = cpos + 1;
							end
						end
					end
					if (!found) result_pass = 0;
				end
			end
		end
	endtask

	integer cycles_on, cycles_off, speedup;
	reg pass_on, pass_off;

	initial begin
		$display("Sudoku easy preset: branch prediction ON vs OFF");

		run_mode(1);
		pass_on = result_pass;  cycles_on = result_cycles;
		$display("[BP ON ]  %0s   cycles = %0d", pass_on ? "PASSED" : "FAILED", cycles_on);

		run_mode(0);
		pass_off = result_pass; cycles_off = result_cycles;
		$display("[BP OFF]  %0s   cycles = %0d", pass_off ? "PASSED" : "FAILED", cycles_off);

		if (pass_on && pass_off && cycles_on > 0) begin
			speedup = (cycles_off * 100) / cycles_on;
			$display("Speedup with branch prediction: %0d.%02dx", speedup / 100, speedup % 100);
		end

		$display(pass_on && pass_off ? "*** BOTH PASSED ***" : "*** FAILED ***");
		$finish;
	end

	always #5 CLK = ~CLK;

endmodule
