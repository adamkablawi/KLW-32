; ===== Pong (2-player network) =====
;
; Launch with:
;   ./emu --listen 9000          (left/blue paddle, host)
;   ./emu --connect <ip> 9000    (right/red paddle, join)
;
; Persistent register plan:
;   R0  = always 0
;   R3  = ball x
;   R4  = ball y
;   R5  = ball dx
;   R8  = ball dy
;   R6  = blue paddle y (left)
;   R7  = red  paddle y (right)
;   R10 = VRAM_BASE
;   R15 = SP
;
; Scratch (reusable per phase):
;   R1, R2     = draw_rect x, y inputs
;   R9         = draw_rect color
;   R11, R12   = inner-loop counters / general scratch
;   R13, R14   = draw_rect width, height
;
; Net role is read from MMIO_NET_ROLE at init and stored in RAM at 'role'.
;   role=0: this instance is left (blue), controlled by W/S
;   role=1: this instance is right (red), controlled by up/down

; ===== Init =====
        LDI  R0, 0
        LDI  R6, 80              ; left paddle y
        LDI  R7, 80              ; right paddle y
        LDI  R3, 126             ; ball x (centered)
        LDI  R4, 94              ; ball y
        LDI  R5, 1               ; ball dx
        LDI  R8, 1               ; ball dy
        LDA  R10, vram_base

        ; Read and store network role
        LDA  R11, MMIO_NET_ROLE
        STA  R11, role

        ; Wait for peer connection
wait_net:
        LDA  R11, MMIO_NET_STATUS
        CMPI R11, 1
        JNE  wait_net

        JMP  frame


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
; flip_dx / flip_dy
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

        ; --------- read keys, move LOCAL paddle only ---------
        LDA  R11, role
        CMPI R11, 0
        JNE  right_keys

        ; role=0: left paddle (blue), W=up  S=down
        LDA  R11, MMIO_KEYS
        LDI  R12, 32             ; bit 5 = W
        AND  R11, R12
        JEQ  skip_lw
        SUBI R6, 2
skip_lw:
        LDA  R11, MMIO_KEYS
        LDI  R12, 128            ; bit 7 = S
        AND  R11, R12
        JEQ  skip_ls
        ADDI R6, 2
skip_ls:
        JMP  after_keys

right_keys:
        ; role=1: right paddle (red), up arrow=up  down arrow=down
        LDA  R11, MMIO_KEYS
        LDI  R12, 1              ; bit 0 = up arrow
        AND  R11, R12
        JEQ  skip_ru
        SUBI R7, 2
skip_ru:
        LDA  R11, MMIO_KEYS
        LDI  R12, 2              ; bit 1 = down arrow
        AND  R11, R12
        JEQ  skip_rd
        ADDI R7, 2
skip_rd:

after_keys:
        ; --------- clamp paddles ---------
        CMPI R6, 0
        JGE  no_l_top
        LDI  R6, 0
no_l_top:
        CMPI R6, 160
        JLT  no_l_bot
        LDI  R6, 160
no_l_bot:
        CMPI R7, 0
        JGE  no_r_top
        LDI  R7, 0
no_r_top:
        CMPI R7, 160
        JLT  no_r_bot
        LDI  R7, 160
no_r_bot:

        ; --------- network exchange: send local paddle, receive remote ---------
        LDA  R11, role
        CMPI R11, 0
        JNE  net_send_right
        STA  R6, MMIO_NET_TX     ; host sends left paddle y
        JMP  net_recv
net_send_right:
        STA  R7, MMIO_NET_TX     ; guest sends right paddle y
net_recv:
        LDA  R11, MMIO_NET_RX    ; get peer's paddle y
        LDA  R12, role
        CMPI R12, 0
        JNE  net_store_left
        MOV  R7, R11             ; host: received value = right paddle
        JMP  after_net
net_store_left:
        MOV  R6, R11             ; guest: received value = left paddle
after_net:

        ; --------- update ball ---------
        ADD  R3, R5              ; ball_x += dx
        ADD  R4, R8              ; ball_y += dy

        ; bounce off top/bottom walls
        CMPI R4, 0
        JGE  no_top_wall
        LDI  R4, 0
        CALL flip_dy
no_top_wall:
        CMPI R4, 188
        JLT  no_bot_wall
        LDI  R4, 188
        CALL flip_dy
no_bot_wall:

        ; --------- left paddle collision ---------
        CMPI R3, 8
        JGE  no_left_col

        MOV  R11, R4
        ADDI R11, 4              ; ball bottom
        CMP  R11, R6             ; ball_bot vs paddle_top
        JLT  no_left_col

        MOV  R11, R6
        ADDI R11, 32             ; paddle bottom
        CMP  R4, R11             ; ball_top vs paddle_bot
        JGE  no_left_col

        LDI  R3, 9
        CALL flip_dx
no_left_col:

        ; --------- right paddle collision ---------
        MOV  R11, R3
        ADDI R11, 4              ; ball right edge
        CMPI R11, 248
        JLT  no_right_col

        MOV  R11, R4
        ADDI R11, 4
        CMP  R11, R7
        JLT  no_right_col

        MOV  R11, R7
        ADDI R11, 32
        CMP  R4, R11
        JGE  no_right_col

        LDI  R3, 243
        CALL flip_dx
no_right_col:

        ; --------- check if ball passed off-screen (score) ---------
        CMPI R3, 0
        JGE  no_left_score
        CALL reset_ball
no_left_score:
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
role:      .word 0
