# =====================================================================
# CG3207 Assignment 4 - pipelined RV32IM with 2-bit BHT + BTB - FPGA demo
# Sudoku solver using plain backtracking.
# RARS default memory map: .text @ 0x00400000 -> AA_IROM.mem
#                          .data @ 0x10010000 -> AA_DMEM.mem
#
# AI ASSISTANCE DECLARATION:
# This program was developed with assistance from Claude
# (Anthropic, Claude Sonnet 5.5). The student reviewed and understands
# the generated code.
#
# Why this showcases the branch predictor:
#   The solver is almost nothing but branches. is_valid scans a row, a column
#   and a 3x3 box with tight loops (back-edge taken 8 times out of 9, which a
#   2-bit BHT predicts well), and the try-next-digit / backtrack control flow
#   is data dependent. The heavy preset executes millions of these. The solve
#   itself is timed with the cycle counter, with no OLED or UART traffic inside
#   the timed region, so the number on the 7-seg is pure solver time.
#
# Inputs:
#   UART RX    type 81 characters: digits 1-9, '0' or '.' for a blank
#              (anything else, e.g. CR/LF/spaces, is ignored). Solves at the 81st.
#              No echo: the 7-seg counts accepted characters (hex, 0x51 = 81).
#   DIP[1:0]   preset: 0 easy, 1 hard, 2 brutal, 3 heavy
#   BTNC       load the DIP-selected preset and solve
#   BTNL       discard a half-typed UART puzzle
#
# Outputs:
#   OLED       9x9 grid, 3x5 digit font. White = given clue, green = solved cell.
#              Boxes alternate dark/black background. Status panel on the right:
#              blue = idle, yellow = solving, green = solved, red = failed.
#   UART TX    solved board (text), trials, backtracks, cycles, milliseconds
#   7-seg      solve time in milliseconds, shown as decimal digits
#
# Register convention:
#   s0 = MMIO_BASE (0xFFFF0000)      s1 = &board   (81 words, 0 = empty)
#   s2 = &orig (clues, 81 words)     s8 = &cell_tbl (row/col/box lookup)
#   solver:  s3 = cell index, s4 = digit, s5 = trials, s6 = backtracks
#   report:  s9 = elapsed cycles, s10 = solved flag
#   input:   s7 = number of UART characters accepted so far
# This CPU has only lw/sw, so the board is one word per cell, and strings are
# packed 4 characters per word and unpacked with shifts.
# =====================================================================

        .eqv    CYCLES_PER_MS 100000        # 100 MHz core clock

        .text
main:
    li      s0, 0xFFFF0000
    la      sp, stack_top
    la      s1, board
    la      s2, orig
    la      s8, cell_tbl

    sw      x0, 0x2C(s0)             # OLED_CTRL = 0: write per OLED_DATA store, 8-bit colour
    li      a0, 0
    li      a1, 0
    li      a2, 96
    li      a3, 64
    li      a4, 0
    jal     ra, fill_rect            # clear screen
    li      a4, 0x03                 # blue = idle
    jal     ra, set_panel
    la      a0, msg_banner
    jal     ra, print_str

idle:
    la      a0, msg_prompt
    jal     ra, print_str
    li      s7, 0

# ---- wait for a UART character or a button ----
poll:
    lw      t0, 0(s0)                # UART_RX_VALID
    bne     t0, x0, got_char
    lw      t0, 0x68(s0)             # PB: [2]=BTNL [1]=BTNC [0]=BTNR
    andi    t1, t0, 2
    bne     t1, x0, load_preset
    andi    t1, t0, 4
    beq     t1, x0, poll
    li      s7, 0                    # BTNL: restart typing
    sw      x0, 0x80(s0)
    j       poll

got_char:
    lw      a0, 4(s0)                # UART_RX (read acks it)
    li      t1, 46                   # '.'
    beq     a0, t1, char_blank
    addi    t2, a0, -48
    li      t3, 10
    bgeu    t2, t3, poll             # not '0'..'9': ignore
    j       char_store
char_blank:
    li      t2, 0
char_store:
    slli    t1, s7, 2
    add     t1, t1, s1
    sw      t2, 0(t1)
    addi    s7, s7, 1
    sw      s7, 0x80(s0)             # 7-seg: cells accepted so far (hex). No UART echo:
                                     # a blocking putc here makes us slower than the sender
                                     # and the single-byte RX register drops characters.
    li      t1, 81
    bne     s7, t1, poll
    j       start

load_preset:
    lw      t0, 0x64(s0)             # DIP
    andi    t0, t0, 3
    li      t1, 324                  # 81 words per preset
    mul     t0, t0, t1
    la      a0, presets
    add     a0, a0, t0
    mv      a1, s1
    jal     ra, copy81
wait_release:
    lw      t0, 0x68(s0)
    andi    t0, t0, 2
    bne     t0, x0, wait_release
    la      a0, msg_preset
    jal     ra, print_str

# ---------------------------------------------------------------
# start: board holds the puzzle. Keep a copy of the clues, show them, solve.
# ---------------------------------------------------------------
start:
    mv      a0, s1
    mv      a1, s2
    jal     ra, copy81               # orig = clues
    jal     ra, render_board         # clues in white
    jal     ra, check_clues
    bne     a0, x0, clues_ok
    li      a4, 0xE0                 # red
    jal     ra, set_panel
    la      a0, msg_invalid
    jal     ra, print_str
    j       idle
clues_ok:
    li      a4, 0xFC                 # yellow = solving
    jal     ra, set_panel
    la      a0, msg_solving
    jal     ra, print_str

    lw      s9, 0xA0(s0)             # cycle counter, start
    jal     ra, solve
    lw      t0, 0xA0(s0)             # cycle counter, end
    sub     s9, t0, s9
    mv      s10, a0

    jal     ra, show_time            # 7-seg: milliseconds
    beq     s10, x0, no_solution
    jal     ra, render_board         # clues white, solved cells green
    li      a4, 0x1C                 # green
    jal     ra, set_panel
    la      a0, msg_solved
    jal     ra, print_str
    jal     ra, print_board
    jal     ra, print_stats
    j       idle
no_solution:
    li      a4, 0xE0                 # red
    jal     ra, set_panel
    la      a0, msg_nosol
    jal     ra, print_str
    jal     ra, print_stats
    j       idle

# ============================================================
# solve: backtracking over the board. Returns a0 = 1 solved, 0 no solution.
# Cells are filled in index order, digits tried 1..9. Same order as
# sudoku_ref.py, so s5 (trials) and s6 (backtracks) must match its output.
# ============================================================
solve:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    li      s3, 0
    li      s5, 0
    li      s6, 0
s_fwd:
    li      t0, 81
s_skip:
    beq     s3, t0, s_solved         # walked past the last cell
    slli    t1, s3, 2
    add     t1, t1, s2
    lw      t1, 0(t1)                # orig[idx]
    beq     t1, x0, s_start          # empty cell
    addi    s3, s3, 1                # clue: skip it
    j       s_skip
s_start:
    li      s4, 1
s_try:
    li      t0, 10
    beq     s4, t0, s_back           # all digits failed
    addi    s5, s5, 1
    mv      a0, s3
    mv      a1, s4
    jal     ra, is_valid
    bne     a0, x0, s_place
    addi    s4, s4, 1
    j       s_try
s_place:
    slli    t1, s3, 2
    add     t1, t1, s1
    sw      s4, 0(t1)
    addi    s3, s3, 1
    j       s_fwd
s_back:                              # this cell is exhausted (and still 0)
s_back_loop:
    addi    s3, s3, -1
    blt     s3, x0, s_none
    slli    t1, s3, 2
    add     t2, t1, s2
    lw      t2, 0(t2)
    bne     t2, x0, s_back_loop      # a clue cannot be changed, keep going back
    add     t1, t1, s1
    lw      s4, 0(t1)                # digit we placed here earlier
    sw      x0, 0(t1)                # erase it: the backtrack
    addi    s6, s6, 1
    addi    s4, s4, 1                # resume with the next digit
    j       s_try
s_solved:
    li      a0, 1
    j       s_ret
s_none:
    li      a0, 0
s_ret:
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# is_valid: a0 = cell index, a1 = digit. Returns a0 = 1 if the digit does not
# appear in the cell's row, column or 3x3 box. Leaf. Clobbers t0-t6.
# cell_tbl word = row_start | col << 8 | box_start << 16 (all as cell indices).
is_valid:
    slli    t0, a0, 2
    add     t0, t0, s8
    lw      t0, 0(t0)
    andi    t1, t0, 0xFF             # row start
    srli    t2, t0, 8
    andi    t2, t2, 0xFF             # column
    srli    t3, t0, 16               # box start
    slli    t1, t1, 2
    add     t1, t1, s1               # &board[row start]
    slli    t2, t2, 2
    add     t2, t2, s1               # &board[col]
    slli    t3, t3, 2
    add     t3, t3, s1               # &board[box start]
    li      t4, 9
v_loop:
    lw      t5, 0(t1)
    beq     t5, a1, v_fail
    lw      t6, 0(t2)
    beq     t6, a1, v_fail
    addi    t1, t1, 4                # next in row
    addi    t2, t2, 36               # next in column
    addi    t4, t4, -1
    bne     t4, x0, v_loop
    lw      t5, 0(t3)
    beq     t5, a1, v_fail
    lw      t6, 4(t3)
    beq     t6, a1, v_fail
    lw      t5, 8(t3)
    beq     t5, a1, v_fail
    lw      t6, 36(t3)
    beq     t6, a1, v_fail
    lw      t5, 40(t3)
    beq     t5, a1, v_fail
    lw      t6, 44(t3)
    beq     t6, a1, v_fail
    lw      t5, 72(t3)
    beq     t5, a1, v_fail
    lw      t6, 76(t3)
    beq     t6, a1, v_fail
    lw      t5, 80(t3)
    beq     t5, a1, v_fail
    li      a0, 1
    jalr    x0, ra, 0
v_fail:
    li      a0, 0
    jalr    x0, ra, 0

# check_clues: a0 = 1 if no given clue conflicts with another, else 0.
# Each clue is lifted out of the board and re-tested with is_valid.
check_clues:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    li      s3, 0
cc_loop:
    slli    t0, s3, 2
    add     t1, t0, s1
    lw      a1, 0(t1)
    beq     a1, x0, cc_next
    sw      x0, 0(t1)
    mv      a0, s3
    jal     ra, is_valid
    slli    t0, s3, 2
    add     t1, t0, s1
    add     t2, t0, s2
    lw      t2, 0(t2)
    sw      t2, 0(t1)                # put the clue back
    beq     a0, x0, cc_bad
cc_next:
    addi    s3, s3, 1
    li      t0, 81
    bne     s3, t0, cc_loop
    li      a0, 1
    j       cc_ret
cc_bad:
    li      a0, 0
cc_ret:
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# ============================================================
# OLED
# ============================================================

# fill_rect: a0 = x, a1 = y, a2 = width, a3 = height, a4 = 8-bit colour.
# Leaf. Clobbers a1, a3, t0, t1.
fill_rect:
fr_row:
    sw      a1, 0x24(s0)             # OLED_ROW
    mv      t0, a0
    add     t1, a0, a2
fr_px:
    sw      t0, 0x20(s0)             # OLED_COL
    sw      a4, 0x28(s0)             # OLED_DATA writes the pixel
    addi    t0, t0, 1
    bne     t0, t1, fr_px
    addi    a1, a1, 1
    addi    a3, a3, -1
    bne     a3, x0, fr_row
    jalr    x0, ra, 0

# set_panel: a4 = colour for the status panel to the right of the grid.
set_panel:
    li      a0, 66
    li      a1, 0
    li      a2, 30
    li      a3, 63
    j       fill_rect                # tail call, returns to our caller

# render_board: draws the 9x9 grid from board[]/orig[]. 7x7 pixels per cell,
# 3x5 glyph at offset (2,1). Leaf. Clobbers s3, s4, s7, a2-a6, t0-t6.
#   s3 = cell index, s4 = row, s7 = col
#   a4 = glyph, a5 = foreground, a6 = background
render_board:
    li      s3, 0
    li      s4, 0
rb_row:
    li      s7, 0
rb_col:
    slli    t0, s3, 2
    add     t1, t0, s1
    lw      t1, 0(t1)                # digit (0 = empty)
    add     t2, t0, s2
    lw      t2, 0(t2)                # clue?
    la      t3, font
    slli    t1, t1, 2
    add     t3, t3, t1
    lw      a4, 0(t3)                # glyph bits
    li      a5, 0xFF                 # clue: white
    bne     t2, x0, rb_fg_done
    li      a5, 0x1C                 # solved cell: green
rb_fg_done:
    slti    t3, s4, 6                # box row = 2 - (r<6) - (r<3)
    slti    t4, s4, 3
    add     t3, t3, t4
    li      t4, 2
    sub     t3, t4, t3
    slti    t5, s7, 6                # box col, same way
    slti    t6, s7, 3
    add     t5, t5, t6
    sub     t5, t4, t5
    add     t3, t3, t5
    andi    t3, t3, 1                # box parity picks the background
    li      a6, 0
    beq     t3, x0, rb_bg_done
    li      a6, 0x24                 # dark grey
rb_bg_done:
    slli    t1, s7, 3                # x0 = col * 7
    sub     t1, t1, s7
    slli    t2, s4, 3                # y0 = row * 7
    sub     t2, t2, s4
    li      a2, 0                    # py
rb_py:
    li      t4, 0                    # 7-bit row mask, bit 6 = leftmost pixel
    addi    t3, a2, -1               # glyph row 0..4 (py 1..5)
    li      t5, 5
    bgeu    t3, t5, rb_mask_done     # unsigned: py = 0 wraps to a huge number
    li      t5, 4
    sub     t5, t5, t3
    slli    t6, t5, 1
    add     t5, t5, t6               # 3 * (4 - glyph row)
    srl     t4, a4, t5
    andi    t4, t4, 7
    slli    t4, t4, 2                # glyph columns land on px 2..4
rb_mask_done:
    add     t5, t2, a2
    sw      t5, 0x24(s0)             # OLED_ROW
    li      a3, 0                    # px
rb_px:
    li      t5, 6
    sub     t5, t5, a3
    srl     t5, t4, t5
    andi    t5, t5, 1
    mv      t6, a6
    beq     t5, x0, rb_put
    mv      t6, a5
rb_put:
    add     t5, t1, a3
    sw      t5, 0x20(s0)             # OLED_COL
    sw      t6, 0x28(s0)             # OLED_DATA writes the pixel
    addi    a3, a3, 1
    li      t5, 7
    bne     a3, t5, rb_px
    addi    a2, a2, 1
    bne     a2, t5, rb_py
    addi    s3, s3, 1
    addi    s7, s7, 1
    li      t5, 9
    bne     s7, t5, rb_col
    addi    s4, s4, 1
    bne     s4, t5, rb_row
    jalr    x0, ra, 0

# ============================================================
# UART output and helpers
# ============================================================

# putc: a0 = character. Leaf. Clobbers t0.
putc:
putc_wait:
    lw      t0, 8(s0)
    andi    t0, t0, 1
    beq     t0, x0, putc_wait
    sw      a0, 12(s0)
    jalr    x0, ra, 0

crlf:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    li      a0, 13
    jal     ra, putc
    li      a0, 10
    jal     ra, putc
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# print_str: a0 = word-aligned string, 4 characters per word, low byte first,
# ends at a zero byte. Clobbers a0, a5-a7, t0.
print_str:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    mv      a5, a0
ps_word:
    lw      a6, 0(a5)
    addi    a5, a5, 4
    li      a7, 4
ps_byte:
    andi    a0, a6, 0xFF
    beq     a0, x0, ps_done
    jal     ra, putc
    srli    a6, a6, 8
    addi    a7, a7, -1
    bne     a7, x0, ps_byte
    j       ps_word
ps_done:
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# print_dec: a0 = unsigned value, printed in decimal. Clobbers a0, a5-a7, t0, t1.
print_dec:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    li      a7, 0                    # digit count
    li      a6, 10
pd_div:
    divu    a5, a0, a6
    mul     t1, a5, a6
    sub     t1, a0, t1               # remainder (no REM instruction here)
    addi    sp, sp, -4
    sw      t1, 0(sp)                # push digit
    addi    a7, a7, 1
    mv      a0, a5
    bne     a0, x0, pd_div
pd_out:
    lw      a0, 0(sp)
    addi    sp, sp, 4
    addi    a0, a0, 48
    jal     ra, putc
    addi    a7, a7, -1
    bne     a7, x0, pd_out
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# print_board: the solved board as text, 3x3 boxes separated by gaps.
# Clobbers s3, s4, s7, a0, t0-t2.
print_board:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    li      s3, 0
    li      s4, 0
pb_row:
    li      s7, 0
pb_col:
    slli    t1, s3, 2
    add     t1, t1, s1
    lw      a0, 0(t1)
    addi    a0, a0, 48
    jal     ra, putc
    li      a0, 32
    jal     ra, putc
    addi    s3, s3, 1
    addi    s7, s7, 1
    li      t2, 3
    beq     s7, t2, pb_gap
    li      t2, 6
    bne     s7, t2, pb_nogap
pb_gap:
    li      a0, 32
    jal     ra, putc
pb_nogap:
    li      t2, 9
    bne     s7, t2, pb_col
    jal     ra, crlf
    addi    s4, s4, 1
    li      t2, 3
    beq     s4, t2, pb_blank
    li      t2, 6
    bne     s4, t2, pb_noblank
pb_blank:
    jal     ra, crlf
pb_noblank:
    li      t2, 9
    bne     s4, t2, pb_row
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# print_stats: trials, backtracks, cycles and milliseconds over UART.
print_stats:
    addi    sp, sp, -4
    sw      ra, 0(sp)
    la      a0, msg_trials
    jal     ra, print_str
    mv      a0, s5
    jal     ra, print_dec
    jal     ra, crlf
    la      a0, msg_backs
    jal     ra, print_str
    mv      a0, s6
    jal     ra, print_dec
    jal     ra, crlf
    la      a0, msg_cycles
    jal     ra, print_str
    mv      a0, s9
    jal     ra, print_dec
    jal     ra, crlf
    la      a0, msg_ms
    jal     ra, print_str
    li      t1, CYCLES_PER_MS
    divu    a0, s9, t1
    jal     ra, print_dec
    jal     ra, crlf
    lw      ra, 0(sp)
    addi    sp, sp, 4
    jalr    x0, ra, 0

# show_time: 7-seg shows s9 / CYCLES_PER_MS as decimal digits (BCD in the hex
# display). Leaf. Clobbers a0, a6, t0-t4.
show_time:
    li      t0, CYCLES_PER_MS
    divu    a0, s9, t0
    li      t0, 0                    # packed BCD
    li      t1, 0                    # shift
    li      t2, 8                    # digits
    li      a6, 10
st_loop:
    divu    t3, a0, a6
    mul     t4, t3, a6
    sub     t4, a0, t4
    sll     t4, t4, t1
    or      t0, t0, t4
    addi    t1, t1, 4
    mv      a0, t3
    addi    t2, t2, -1
    bne     t2, x0, st_loop
    sw      t0, 0x80(s0)
    jalr    x0, ra, 0

# copy81: copies 81 words from a0 to a1. Leaf. Clobbers a0, a1, t0, t1.
copy81:
    li      t0, 81
c81_loop:
    lw      t1, 0(a0)
    sw      t1, 0(a1)
    addi    a0, a0, 4
    addi    a1, a1, 4
    addi    t0, t0, -1
    bne     t0, x0, c81_loop
    jalr    x0, ra, 0

# ============================================================
# Data
# ============================================================
        .data
        .align 2
msg_banner:  .asciz "\r\n=== CG3207 Sudoku backtracking demo ===\r\n"
        .align 2
msg_prompt:  .asciz "DIP[1:0] preset + BTNC, or type 81 digits (. or 0 = blank), BTNL = clear\r\n"
        .align 2
msg_preset:  .asciz "Preset loaded\r\n"
        .align 2
msg_solving: .asciz "Solving...\r\n"
        .align 2
msg_solved:  .asciz "SOLVED\r\n"
        .align 2
msg_nosol:   .asciz "NO SOLUTION\r\n"
        .align 2
msg_invalid: .asciz "INVALID PUZZLE (clues conflict)\r\n"
        .align 2
msg_trials:  .asciz "Trials: "
        .align 2
msg_backs:   .asciz "Backtracks: "
        .align 2
msg_cycles:  .asciz "Cycles: "
        .align 2
msg_ms:      .asciz "Time (ms): "
        .align 2

# 3x5 digit glyphs 0-9, one word each, 15 bits, top row in the high bits.
font:
    .word 0x7b6f, 0x2c97, 0x73e7, 0x73cf, 0x5bc9, 0x79cf, 0x79ef, 0x7249, 0x7bef, 0x7bcf

# Per cell: row_start | col << 8 | box_start << 16 (cell indices).
cell_tbl:
    .word 0x0, 0x100, 0x200, 0x30300, 0x30400, 0x30500, 0x60600, 0x60700, 0x60800
    .word 0x9, 0x109, 0x209, 0x30309, 0x30409, 0x30509, 0x60609, 0x60709, 0x60809
    .word 0x12, 0x112, 0x212, 0x30312, 0x30412, 0x30512, 0x60612, 0x60712, 0x60812
    .word 0x1b001b, 0x1b011b, 0x1b021b, 0x1e031b, 0x1e041b, 0x1e051b, 0x21061b, 0x21071b, 0x21081b
    .word 0x1b0024, 0x1b0124, 0x1b0224, 0x1e0324, 0x1e0424, 0x1e0524, 0x210624, 0x210724, 0x210824
    .word 0x1b002d, 0x1b012d, 0x1b022d, 0x1e032d, 0x1e042d, 0x1e052d, 0x21062d, 0x21072d, 0x21082d
    .word 0x360036, 0x360136, 0x360236, 0x390336, 0x390436, 0x390536, 0x3c0636, 0x3c0736, 0x3c0836
    .word 0x36003f, 0x36013f, 0x36023f, 0x39033f, 0x39043f, 0x39053f, 0x3c063f, 0x3c073f, 0x3c083f
    .word 0x360048, 0x360148, 0x360248, 0x390348, 0x390448, 0x390548, 0x3c0648, 0x3c0748, 0x3c0848

# Presets, 81 words each (0 = blank). Order matches DIP[1:0] = 0..3.
presets:
    # 0: easy (37,652 trials)
    .word 5, 3, 0, 0, 7, 0, 0, 0, 0
    .word 6, 0, 0, 1, 9, 5, 0, 0, 0
    .word 0, 9, 8, 0, 0, 0, 0, 6, 0
    .word 8, 0, 0, 0, 6, 0, 0, 0, 3
    .word 4, 0, 0, 8, 0, 3, 0, 0, 1
    .word 7, 0, 0, 0, 2, 0, 0, 0, 6
    .word 0, 6, 0, 0, 0, 0, 2, 8, 0
    .word 0, 0, 0, 4, 1, 9, 0, 0, 5
    .word 0, 0, 0, 0, 8, 0, 0, 7, 9
    # 1: hard (170,978 trials)
    .word 0, 0, 0, 0, 0, 0, 9, 0, 7
    .word 0, 0, 0, 4, 2, 0, 1, 8, 0
    .word 0, 0, 0, 7, 0, 5, 0, 2, 6
    .word 1, 0, 0, 9, 0, 4, 0, 0, 0
    .word 0, 5, 0, 0, 0, 0, 0, 4, 0
    .word 0, 0, 0, 5, 0, 7, 0, 0, 9
    .word 9, 2, 0, 1, 0, 8, 0, 0, 0
    .word 0, 3, 4, 0, 5, 9, 0, 0, 0
    .word 5, 0, 7, 0, 0, 0, 0, 0, 0
    # 2: brutal (445,778 trials)
    .word 8, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 3, 6, 0, 0, 0, 0, 0
    .word 0, 7, 0, 0, 9, 0, 2, 0, 0
    .word 0, 5, 0, 0, 0, 7, 0, 0, 0
    .word 0, 0, 0, 0, 4, 5, 7, 0, 0
    .word 0, 0, 0, 1, 0, 0, 0, 3, 0
    .word 0, 0, 1, 0, 0, 0, 0, 6, 8
    .word 0, 0, 8, 5, 0, 0, 0, 1, 0
    .word 0, 9, 0, 0, 0, 0, 4, 0, 0
    # 3: heavy (3,772,491 trials)
    .word 0, 0, 0, 0, 0, 6, 0, 0, 0
    .word 0, 5, 9, 0, 0, 0, 0, 0, 8
    .word 2, 0, 0, 0, 0, 8, 0, 0, 0
    .word 0, 4, 5, 0, 0, 0, 0, 0, 0
    .word 0, 0, 3, 0, 0, 0, 0, 0, 0
    .word 0, 0, 6, 0, 0, 3, 0, 5, 4
    .word 0, 0, 0, 3, 2, 5, 0, 0, 6
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0
    .word 0, 0, 0, 0, 0, 0, 0, 0, 0

board:  .space 324
orig:   .space 324

        .align 2
        .space 256
stack_top:
