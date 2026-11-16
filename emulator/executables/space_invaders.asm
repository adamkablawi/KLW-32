; ============================================================
; KLW-32 Space Invaders
; ============================================================
; R0       always 0 (never written)
; R1-R3    arguments / return values
; R4-R10   caller-saved scratch
; R11-R12  callee-saved
; R13-R14  internal helper scratch
; R15      stack pointer (SP)
; ============================================================

LDI  R0, 0
LDI  R11, 122
CALL restart_game

; ============================================================
; Frame loop
; ============================================================
frame:
    LDA  R6, game_state
    CMPI R6, 0
    JEQ  game_active

    ; ----- end screen branch -----
    CMPI R6, 1
    JEQ  draw_win
    LDA  R1, lose_color
    JMP  do_end_screen
draw_win:
    LDA  R1, win_color
do_end_screen:
    CALL fill_vram
    STA  R0, MMIO_VSYNC
end_wait:
    LDA  R6, MMIO_VSYNC
    CMPI R6, 0
    JNE  end_wait

    ; small busy delay so SDL has time to deliver pending events
    LDI  R8, 1000
delay_loop:
    SUBI R8, 1
    CMPI R8, 0
    JGE  delay_loop

    LDA  R6, MMIO_KEY_PRESS
    LDI  R7, 2
    AND  R6, R7
    JEQ  no_restart_end
    CALL restart_game
no_restart_end:
    JMP  frame

game_active:
    CALL clear
    ; read key_press once for this frame
    LDA  R10, MMIO_KEY_PRESS

    ; check space (bit 4)
    MOV  R6, R10
    LDI  R7, 16
    AND  R6, R7
    JEQ  no_space
    CALL handle_bullet
no_space:

    ; check down (bit 1) for restart
    MOV  R6, R10
    LDI  R7, 2
    AND  R6, R7
    JEQ  no_restart
    CALL restart_game
no_restart:

    CALL draw_bullets
    CALL draw_aliens

    ; left/right movement
    LDA  R6, MMIO_KEYS
    LDI  R13, 4
    AND  R6, R13
    JEQ  skip_left
    SUBI R11, 1
    CMPI R11, 0
    JGE  skip_left
    LDI  R11, 0
skip_left:
    LDA  R6, MMIO_KEYS
    LDI  R13, 8
    AND  R6, R13
    JEQ  skip_right
    ADDI R11, 1
    CMPI R11, 245
    JLT  skip_right
    LDI  R11, 244
skip_right:

    MOV  R1, R11
    LDI  R2, 168
    LDA  R5, player_color
    CALL draw_ship

    CALL check_game_over

    STA  R0, MMIO_VSYNC
wait:
    LDA  R6, MMIO_VSYNC
    CMPI R6, 0
    JNE  wait
    JMP  frame

; ============================================================
; restart_game: reset all state to start a new round
; ============================================================
restart_game:
    ; copy aliens_init into aliens
    LDA  R5, aliens_init_addr
    LDA  R6, aliens_addr
    LDI  R7, 0
rg_alien_loop:
    CMPI R7, 24
    JGE  rg_aliens_done
    LDX  R8, R5, R7
    STX  R8, R6, R7
    ADDI R7, 1
    JMP  rg_alien_loop
rg_aliens_done:

    ; clear all 64 bullets
    LDA  R5, bullet_addr
    LDI  R6, -1
    LDI  R7, 0
rg_bullet_loop:
    CMPI R7, 64
    JGE  rg_bullets_done
    STX  R6, R5, R7
    ADDI R7, 1
    JMP  rg_bullet_loop
rg_bullets_done:

    STA  R0, alien_tick
    STA  R0, game_state
    LDI  R11, 122
    RET

; ============================================================
; check_game_over: sets game_state to 1 (win) or 2 (lose)
; ============================================================
check_game_over:
    LDA  R5, aliens_addr
    LDI  R6, 0
    LDI  R7, 0

    LDA  R8, vram_base
    LDI  R9, 168
    SHL  R9, 8
    ADD  R8, R9

cgo_loop:
    CMPI R6, 24
    JGE  cgo_check_win

    LDX  R10, R5, R6
    CMPI R10, 0
    JLT  cgo_next

    ADDI R7, 1

    CMP  R10, R8
    JLT  cgo_next
    LDI  R10, 2
    STA  R10, game_state
    RET

cgo_next:
    ADDI R6, 1
    JMP  cgo_loop

cgo_check_win:
    CMPI R7, 0
    JNE  cgo_done
    LDI  R10, 1
    STA  R10, game_state

cgo_done:
    RET

; ============================================================
; fill_vram: paint entire screen with R1 color
; ============================================================
fill_vram:
    LDA  R13, vram_base
    LDA  R14, vram_end
fv_loop:
    CMP  R13, R14
    JGE  fv_done
    STX  R1, R13, R0
    ADDI R13, 1
    JMP  fv_loop
fv_done:
    RET

; ============================================================
; handle_bullet: spawn into first free slot
; ============================================================
handle_bullet:
    LDA R5, bullet_addr
    LDI R8, 0

find_free_bullet:
    CMPI R8, 64
    JGE  new_bullets_done

    LDX R6, R5, R8
    CMPI R6, 0
    JGE  bullet_exists

    LDI R7, 165
    SHL R7, 8
    ADD R7, R11
    ADDI R7, 5
    LDA R6, vram_base
    ADD R6, R7
    STX R6, R5, R8
    JMP new_bullets_done

bullet_exists:
    ADDI R8, 1
    JMP  find_free_bullet

new_bullets_done:
    RET

; ============================================================
; draw_bullets: draw + move all active bullets, kill aliens on hit
; ============================================================
draw_bullets:
    LDA R5, bullet_addr
    LDI R8, 0

bullet_loop:
    CMPI R8, 64
    JGE  bullets_done

    LDX R6, R5, R8
    CMPI R6, 0
    JLT  bullet_dne

    LDA R7, player_color
    STX R7, R6, R0
    ADDI R6, 1
    STX R7, R6, R0
    ADDI R6, 255
    STX R7, R6, R0
    ADDI R6, 1
    STX R7, R6, R0
    ADDI R6, 255
    STX R7, R6, R0
    ADDI R6, 1
    STX R7, R6, R0
    ADDI R6, 255
    STX R7, R6, R0
    ADDI R6, 1
    STX R7, R6, R0
    ADDI R6, 255
    STX R7, R6, R0
    ADDI R6, 1
    STX R7, R6, R0

    LDX R6, R5, R8
    SUBI R6, 256

    CALL check_bullet_kill

    LDA R9, vram_base
    CMP R6, R9
    JGE store_new_bullet
    LDI R6, -1

store_new_bullet:
    STX R6, R5, R8

bullet_dne:
    ADDI R8, 1
    JMP  bullet_loop

bullets_done:
    RET

; ============================================================
; check_bullet_kill: tests bullet at R6 against all aliens
; ============================================================
check_bullet_kill:
    LDA  R13, aliens_addr
    LDI  R9, 1024
    SHL  R9, 1                     ; R9 = 2048
    LDI  R14, 0

cbk_loop:
    CMPI R14, 24
    JGE  cbk_done

    LDX  R10, R13, R14
    CMPI R10, 0
    JLT  cbk_next

    MOV  R4, R6
    SUB  R4, R10

    CMPI R4, 0
    JLT  cbk_check_right
    CMP  R4, R9
    JGE  cbk_check_right

    LDI  R3, 255
    AND  R4, R3
    CMPI R4, 12
    JLT  cbk_hit

cbk_check_right:
    MOV  R4, R6
    ADDI R4, 1
    SUB  R4, R10

    CMPI R4, 0
    JLT  cbk_next
    CMP  R4, R9
    JGE  cbk_next

    LDI  R3, 255
    AND  R4, R3
    CMPI R4, 12
    JGE  cbk_next

cbk_hit:
    LDI  R10, -1
    STX  R10, R13, R14
    LDI  R6, -1
    JMP  cbk_done

cbk_next:
    ADDI R14, 1
    JMP  cbk_loop

cbk_done:
    RET

; ============================================================
; draw_ship: render player ship
; ============================================================
draw_ship:
    MOV  R6, R1
    MOV  R7, R2
    LDA  R8, ship_widths_addr
    LDI  R9, 0

sh_row_loop:
    CMPI R9, 7
    JGE  sh_done

    LDX  R10, R8, R9
    LDI  R4, 12
    SUB  R4, R10
    SHR  R4, 1
    LDI  R3, 0

sh_col_loop:
    CMP  R3, R10
    JGE  sh_row_done
    MOV  R1, R6
    ADD  R1, R4
    ADD  R1, R3
    MOV  R2, R7
    ADD  R2, R9
    CALL put_pixel
    ADDI R3, 1
    JMP  sh_col_loop

sh_row_done:
    ADDI R9, 1
    JMP  sh_row_loop

sh_done:
    RET

; ============================================================
; draw_aliens: tick, draw, optionally move
; ============================================================
draw_aliens:
    LDA  R4, alien_tick
    ADDI R4, 1
    CMPI R4, 10
    JLT  da_no_move
    LDI  R4, 0
    LDI  R5, 1
    JMP  da_save_tick
da_no_move:
    LDI  R5, 0
da_save_tick:
    STA  R4, alien_tick

    LDI  R6, 0
aliens_loop:
    CMPI R6, 24
    JGE  aliens_done

    LDA  R7, aliens_addr
    LDX  R7, R7, R6

    CMPI R7, 0
    JLT  next_alien

    LDA  R8, alien_color
    CALL draw_alien

    CMPI R5, 0
    JEQ  next_alien
    ADDI R7, 256
    LDA  R8, aliens_addr
    STX  R7, R8, R6

next_alien:
    ADDI R6, 1
    JMP  aliens_loop
aliens_done:
    RET

; ============================================================
; draw_alien: 12x8 invader bitmap at R7, color R8
; ============================================================
draw_alien:
    LDA  R9, alien_bitmap_addr
    LDI  R10, 0

al_row:
    CMPI R10, 8
    JGE  al_done

    LDX  R3, R9, R10
    MOV  R13, R10
    SHL  R13, 8
    ADD  R13, R7

    LDI  R4, 0
    LDI  R14, 1024
    SHL  R14, 1                    ; R14 = 2048

al_col:
    CMPI R4, 12
    JGE  al_next_row
    MOV  R1, R3
    AND  R1, R14
    JEQ  al_skip_pixel
    STX  R8, R13, R4
al_skip_pixel:
    SHR  R14, 1
    ADDI R4, 1
    JMP  al_col

al_next_row:
    ADDI R10, 1
    JMP  al_row

al_done:
    RET

; ============================================================
; clear: zero all VRAM
; ============================================================
clear:
    LDA  R13, vram_base
    LDA  R14, vram_end
cl_loop:
    CMP  R13, R14
    JGE  cl_done
    STX  R0, R13, R0
    ADDI R13, 1
    JMP  cl_loop
cl_done:
    RET

; ============================================================
; put_pixel: single pixel with clipping
; ============================================================
put_pixel:
    CMPI R1, 0
    JLT  pp_skip
    CMPI R1, 256
    JGE  pp_skip
    CMPI R2, 0
    JLT  pp_skip
    CMPI R2, 192
    JGE  pp_skip

    MOV  R13, R2
    SHL  R13, 8
    ADD  R13, R1
    LDA  R14, vram_base
    ADD  R13, R14
    STX  R5, R13, R0
pp_skip:
    RET

; ============================================================
; Data
; ============================================================
vram_base:        .word VRAM_BASE
vram_end:         .word VRAM_END
player_color:     .word 0x0000FF00
alien_color:      .word 0x0000FF00
win_color:        .word 0x0000FF00
lose_color:       .word 0x00FF0000

game_state:       .word 0
alien_tick:       .word 0

bullet_addr: .word bullet
bullet:
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1
    .word -1

ship_widths_addr: .word ship_widths
ship_widths:
    .word 2
    .word 4
    .word 4
    .word 10
    .word 12
    .word 12
    .word 12

alien_bitmap_addr: .word alien_bitmap
alien_bitmap:
    .word 0x108
    .word 0x0F0
    .word 0x3FC
    .word 0x6F6
    .word 0xFFF
    .word 0xBFD
    .word 0xA05
    .word 0x30C

aliens_init_addr: .word aliens_init
aliens_init:
    ; Row 0 (y = 20)
    .word 0x000E140A
    .word 0x000E142A
    .word 0x000E144A
    .word 0x000E146A
    .word 0x000E148A
    .word 0x000E14AA
    .word 0x000E14CA
    .word 0x000E14EA

    ; Row 1 (y = 48)
    .word 0x000E300A
    .word 0x000E302A
    .word 0x000E304A
    .word 0x000E306A
    .word 0x000E308A
    .word 0x000E30AA
    .word 0x000E30CA
    .word 0x000E30EA

    ; Row 2 (y = 76)
    .word 0x000E4C0A
    .word 0x000E4C2A
    .word 0x000E4C4A
    .word 0x000E4C6A
    .word 0x000E4C8A
    .word 0x000E4CAA
    .word 0x000E4CCA
    .word 0x000E4CEA

aliens_addr: .word aliens
aliens:
    .fill 24, 0