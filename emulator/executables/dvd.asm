; R0 always 0
; R1 x
; R2 y
; R3 dx
; R4 dy
; R5 always 1
; R6 comp
; R7 VRAM pointer
; R8 VRAM end
; R9 color
; R10 fill
; R11 pixel col
; R12 pixel row
; R13 w
; R14 h

LDI R0, 0
LDI R1, 128
LDI R2, 96
LDI R3, 1
LDI R4, 1
LDI R5, 1
LDA R9, white
LDA R10, start
LDI R13, 10
LDI R14, 10
JMP frame

; auxillary executions

clear:
        CMP R7, R8
        JGE clear_done

        STX R0, R7, R0
        ADD R7, R5
        JMP clear

clear_done:
        RET

draw_pixel_row:
        ; must return something
        CMP R11, R13
        JGE row_done
        STX R9, R7, R11
        ADD R11, R5
        JMP draw_pixel_row

row_done:
        ADD R12, R5
        LDI R11, 0
        LDI R6, 256
        ADD R7, R6
        RET

draw_pixel:
        MOV R6, R2
        LDI R11, 256
        MUL R6, R11
        ADD R6, R1
        LDA R10, start
        ADD R6, R10
        MOV R7, R6
        LDI R11, 0 ; col
        LDI R12, 0 ; row
        ; Now we are at the top left pixel
        
        next_row:
        CMP R12, R14
        JGE draw_pixel_done
        CALL draw_pixel_row
        JMP next_row

draw_pixel_done:
        LDI R11, 0
        LDI R12, 0
        RET

change_dx:
        LDI R6, 0
        SUB R6, R3
        MOV R3, R6
        RET

change_dy:
        LDI R6, 0
        SUB R6, R4
        MOV R4, R6
        RET

; main frame

frame:
        LDA R7, start
        LDA R8, end
        CALL clear

        CALL draw_pixel

        LDI R11, 256
        SUB R11, R13
        CMP R1, R11
        JNE skip1
        CALL change_dx
        skip1:
        CMP R1, R0
        JNE skip2
        CALL change_dx
        skip2:

        LDI R11, 192
        SUB R11, R14
        CMP R2, R11
        JNE skip3
        CALL change_dy
        skip3:
        CMP R2, R0
        JNE skip4
        CALL change_dy
        skip4:

        ADD R1, R3
        ADD R2, R4

        STA R0, MMIO_VSYNC
        
wait_vsync:
        LDA R6, MMIO_VSYNC
        CMP R6, R0
        JNE wait_vsync
        JMP frame

start: .word VRAM_BASE
end:  .word VRAM_END
white: .word 0x00FFFFFF