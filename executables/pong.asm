; ===== Pong =====
;
; Persistent register plan:
;   R0  = always 0
;   R3  = ball x
;   R4  = ball y
;   R5  = ball dx
;   R8  = ball dy
;   R6  = blue paddle y (left, W/S)
;   R7  = red  paddle y (right, up/down)
;   R10 = VRAM_BASE
;   R15 = SP
;
; Scratch (reusable per phase):
;   R1, R2     = draw_rect x, y inputs
;   R9         = draw_rect color
;   R11, R12   = inner-loop counters / general scratch
;   R13, R14   = draw_rect width, height
;
; Constants picked for the layout:
;   paddle width  = 4
;   paddle height = 32
;   ball size     = 4 x 4
;   left  paddle x = 4..7      (collision when ball_x <= 8 and >= 4)
;   right paddle x = 248..251  (collision when ball_x+4 >= 248)
;   screen = 256 x 192
;   max paddle y = 192 - 32 = 160
;   max ball y   = 192 - 4  = 188

; ===== Init =====
        LDI  R0, 0
        LDI  R6, 80              ; left paddle y
        LDI  R7, 80              ; right paddle y
        LDI  R3, 126             ; ball x (centered)
        LDI  R4, 94              ; ball y
        LDI  R5, 1               ; ball dx
        LDI  R8, 1               ; ball dy
        LDA  R10, vram_base

        JMP frame


; =====================================================================
; clear: zero out VRAM
; =====================================================================

clear:
        LDA  R11, vram_base
        LDA  R12, vram_end
clear_loop:
        CMP  R11, R12
        JGE  clear_done
        STX  R0, R11, R0
        ADDI R11, 1
        JMP  clear_loop
clear_done:
        RET

; =====================================================================
; draw_rect: fill a rectangle
; inputs: R1 (x), R2 (y), R9 (color), R13 (width), R14 (height)
; clobbers: R1, R2, R11, R12
; =====================================================================

draw_rect:
        SHL  R2, 8               ; y * 256
        ADD  R2, R1              ; + x
        ADD  R2, R10             ; + VRAM_BASE
        
        ; R2 is now top-left address

        LDI  R12, 0              ; row
row_loop:
        CMP  R12, R14
        JGE  draw_rect_done

        LDI  R11, 0              ; col
col_loop:
        CMP  R11, R13
        JGE  row_done
        STX  R9, R2, R11
        ADDI R11, 1
        JMP  col_loop

row_done:
        LDI  R11, 256
        ADD  R2, R11             ; advance to next screen row
        ADDI R12, 1
        JMP  row_loop

draw_rect_done:
        RET

; =====================================================================
; flip_dx: ball_dx = -ball_dx  (R5 = -R5)
; =====================================================================

flip_dx:
        LDI  R11, 0
        SUB  R11, R5
        MOV  R5, R11
        RET

flip_dy:
        LDI  R11, 0
        SUB  R11, R8
        MOV  R8, R11
        RET

; =====================================================================
; reset_ball: center the ball, keep direction
; =====================================================================

reset_ball:
        LDI  R3, 126
        LDI  R4, 94
        RET

; =====================================================================
; main frame loop
; =====================================================================

frame:
        CALL clear

        ; --------- read keys, move paddles ---------
        ; up arrow (bit 0) -> right paddle up
        LDA  R11, MMIO_KEYS
        LDI  R12, 1
        AND  R11, R12
        JEQ  skip_up
        SUBI R7, 2
skip_up:
        ; down arrow (bit 1) -> right paddle down
        LDA  R11, MMIO_KEYS
        LDI  R12, 2
        AND  R11, R12
        JEQ  skip_down
        ADDI R7, 2
skip_down:
        ; W (bit 5) -> left paddle up
        LDA  R11, MMIO_KEYS
        LDI  R12, 32
        AND  R11, R12
        JEQ  skip_w
        SUBI R6, 2
skip_w:
        ; S (bit 7) -> left paddle down
        LDA  R11, MMIO_KEYS
        LDI  R12, 128
        AND  R11, R12
        JEQ  skip_s
        ADDI R6, 2
skip_s:
        ; --------- clamp paddles ---------
        ; left paddle (R6)
        CMPI R6, 0
        JGE  no_l_top
        LDI  R6, 0
no_l_top:
        CMPI R6, 160
        JLT  no_l_bot
        LDI  R6, 160
no_l_bot:
        ; right paddle (R7)
        CMPI R7, 0
        JGE  no_r_top
        LDI  R7, 0
no_r_top:
        CMPI R7, 160
        JLT  no_r_bot
        LDI  R7, 160
no_r_bot:
        ; --------- update ball ---------
        ADD  R3, R5              ; ball_x += dx
        ADD  R4, R8              ; ball_y += dy
        ; --------- bounce off top/bottom walls ---------
        ; if ball_y < 0, flip dy and clamp
        CMPI R4, 0
        JGE  no_top_wall
        LDI  R4, 0
        CALL flip_dy
no_top_wall:
        ; if ball_y > 188 (192 - 4), flip dy and clamp
        CMPI R4, 188
        JLT  no_bot_wall
        LDI  R4, 188
        CALL flip_dy
no_bot_wall:
        ; --------- left paddle collision ---------
        ; ball collides with left paddle if:
        ;   ball_x <= 8  (paddle right edge = 4+4 = 8)
        ;   AND ball_x+4 >= 4  (always true if x>=0, skip)
        ;   AND ball_y+4 >= R6  (ball bottom past paddle top)
        ;   AND ball_y <= R6+32 (ball top before paddle bottom)
        CMPI R3, 8
        JGE  no_left_col

        ; check vertical overlap: ball_y+4 >= R6 and ball_y <= R6+32
        MOV  R11, R4
        ADDI R11, 4              ; ball bottom
        CMP  R11, R6             ; ball_bot vs paddle_top
        JLT  no_left_col         ; ball is above paddle top, no hit

        MOV  R11, R6
        ADDI R11, 32             ; paddle bottom
        CMP  R4, R11             ; ball_top vs paddle_bot
        JGE  no_left_col         ; ball is below paddle bottom, no hit

        ; collision! flip dx and push ball out of paddle
        LDI  R3, 9               ; just past paddle
        CALL flip_dx
no_left_col:
        ; --------- right paddle collision ---------
        ; ball collides with right paddle if:
        ;   ball_x+4 >= 248
        ;   AND vertical overlap with R7
        MOV  R11, R3
        ADDI R11, 4              ; ball right edge
        CMPI R11, 248
        JLT  no_right_col

        ; vertical overlap (same pattern)
        MOV  R11, R4
        ADDI R11, 4
        CMP  R11, R7
        JLT  no_right_col

        MOV  R11, R7
        ADDI R11, 32
        CMP  R4, R11
        JGE  no_right_col

        ; collision! push ball back and flip
        LDI  R3, 243             ; 248 - 4 - 1
        CALL flip_dx
no_right_col:
        ; --------- check if ball passed off-screen (score) ---------
        ; if ball_x < 0, right scored, reset
        CMPI R3, 0
        JGE  no_left_score
        CALL reset_ball
no_left_score:
        ; if ball_x > 252, left scored, reset
        CMPI R3, 252
        JLT  no_right_score
        CALL reset_ball
no_right_score:
        ; --------- draw left (blue) paddle ---------
        LDI  R1, 4
        MOV  R2, R6
        LDA  R9, blue
        LDI  R13, 4
        LDI  R14, 32
        CALL draw_rect

        ; --------- draw right (red) paddle ---------
        LDI  R1, 248
        MOV  R2, R7
        LDA  R9, red
        LDI  R13, 4
        LDI  R14, 32
        CALL draw_rect

        ; --------- draw ball (white) ---------
        MOV  R1, R3
        MOV  R2, R4
        LDA  R9, white
        LDI  R13, 4
        LDI  R14, 4
        CALL draw_rect

        ; --------- present frame, wait, repeat ---------
        STA  R0, MMIO_VSYNC
wait_vsync:
        LDA  R11, MMIO_VSYNC
        CMPI R11, 0
        JNE  wait_vsync
        JMP  frame

vram_base: .word VRAM_BASE
vram_end:  .word VRAM_END
red:       .word 0x00FF0000
blue:      .word 0x000000FF
white:     .word 0x00FFFFFF