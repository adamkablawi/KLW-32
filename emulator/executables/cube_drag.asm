; ============================================================
; KLW-32 Mouse-Controlled Rotating Wireframe Cube
; ============================================================
; Click and drag to rotate. Drag right/left → Y axis spin.
; Drag up/down → X axis spin. Cube stays put when not dragging.
; ============================================================

LDI  R0, 0

        ; initialize last_mouse to current position so first-frame
        ; delta is zero (avoids a jolt on startup)
        LDA  R1, MMIO_MOUSE_X
        LDA  R2, last_mouse_x_addr
        STX  R1, R2, R0
        LDA  R1, MMIO_MOUSE_Y
        LDA  R2, last_mouse_y_addr
        STX  R1, R2, R0

frame:
        CALL clear

        ; ---- read mouse state and update angles ----
        LDA  R4, MMIO_MOUSE_BTN
        LDI  R5, 1
        AND  R4, R5
        JEQ  no_drag                   ; if left not held, skip angle update

        ; left is held: compute deltas and add to angles
        LDA  R4, MMIO_MOUSE_X
        LDA  R5, last_mouse_x_addr
        LDX  R6, R5, R0                ; R6 = last_mouse_x
        SUB  R4, R6                    ; R4 = current_x - last_x = dx

        ; angle_y += dx
        LDA  R7, angle_y_addr
        LDX  R8, R7, R0
        ADD  R8, R4
        STX  R8, R7, R0

        LDA  R4, MMIO_MOUSE_Y
        LDA  R5, last_mouse_y_addr
        LDX  R6, R5, R0
        SUB  R4, R6                    ; R4 = dy

        ; angle_x += dy
        LDA  R7, angle_x_addr
        LDX  R8, R7, R0
        ADD  R8, R4
        STX  R8, R7, R0

no_drag:
        ; always update last_mouse_x/y to current
        LDA  R4, MMIO_MOUSE_X
        LDA  R5, last_mouse_x_addr
        STX  R4, R5, R0
        LDA  R4, MMIO_MOUSE_Y
        LDA  R5, last_mouse_y_addr
        STX  R4, R5, R0

        ; ---- rotate around Y ----
        LDA  R11, angle_y_addr
        LDX  R11, R11, R0

        LDI  R12, 0
rot_y_loop:
        CMPI R12, 8
        JGE  rot_y_done

        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12

        LDA  R1, verts_addr
        ADD  R1, R4
        LDA  R2, rotated_addr
        ADD  R2, R4
        MOV  R3, R11
        CALL rotate_vertex_y

        ADDI R12, 1
        JMP  rot_y_loop
rot_y_done:

        ; ---- rotate around X (in-place on rotated[]) ----
        LDA  R11, angle_x_addr
        LDX  R11, R11, R0

        LDI  R12, 0
rot_x_loop:
        CMPI R12, 8
        JGE  rot_x_done

        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12

        LDA  R1, rotated_addr
        ADD  R1, R4
        LDA  R2, rotated_addr
        ADD  R2, R4
        MOV  R3, R11
        CALL rotate_vertex_x

        ADDI R12, 1
        JMP  rot_x_loop
rot_x_done:

        ; ---- project ----
        LDI  R12, 0
proj_loop:
        CMPI R12, 8
        JGE  proj_done

        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12

        LDA  R1, rotated_addr
        ADD  R1, R4

        MOV  R4, R12
        SHL  R4, 1
        LDA  R2, projected_addr
        ADD  R2, R4

        CALL project_vertex

        ADDI R12, 1
        JMP  proj_loop
proj_done:

        ; ---- draw 12 edges ----
        LDI  R11, 0
edge_loop:
        CMPI R11, 12
        JGE  edge_done

        MOV  R12, R11
        SHL  R12, 1
        LDA  R4, edges_addr
        LDX  R5, R4, R12
        ADDI R12, 1
        LDX  R6, R4, R12

        MOV  R7, R5
        SHL  R7, 1
        LDA  R8, projected_addr
        LDX  R1, R8, R7
        ADDI R7, 1
        LDX  R2, R8, R7

        MOV  R7, R6
        SHL  R7, 1
        LDX  R3, R8, R7
        ADDI R7, 1
        LDX  R4, R8, R7

        LDA  R5, color
        CALL draw_line

        ADDI R11, 1
        JMP  edge_loop
edge_done:

        STA  R0, MMIO_VSYNC
wait_vsync:
        LDA  R4, MMIO_VSYNC
        CMPI R4, 0
        JNE  wait_vsync
        JMP  frame


; ============================================================
; clear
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
; rotate_vertex_y
; ============================================================
rotate_vertex_y:
        LDX  R4, R1, R0
        ADDI R1, 1
        LDX  R5, R1, R0
        ADDI R1, 1
        LDX  R6, R1, R0
        SUBI R1, 2

        MOV  R9, R3
        CALL lookup_cos
        MOV  R7, R9
        MOV  R9, R3
        CALL lookup_sin
        MOV  R8, R9

        MOV  R9, R4
        MUL  R9, R7
        MOV  R10, R6
        MUL  R10, R8
        ADD  R9, R10
        ASR  R9, 8

        MOV  R10, R6
        MUL  R10, R7
        MUL  R4, R8
        SUB  R10, R4
        ASR  R10, 8

        STX  R9, R2, R0
        ADDI R2, 1
        STX  R5, R2, R0
        ADDI R2, 1
        STX  R10, R2, R0
        SUBI R2, 2
        RET


; ============================================================
; rotate_vertex_x
; ============================================================
rotate_vertex_x:
        LDX  R4, R1, R0
        ADDI R1, 1
        LDX  R5, R1, R0
        ADDI R1, 1
        LDX  R6, R1, R0
        SUBI R1, 2

        MOV  R9, R3
        CALL lookup_cos
        MOV  R7, R9
        MOV  R9, R3
        CALL lookup_sin
        MOV  R8, R9

        MOV  R9, R5
        MUL  R9, R7
        MOV  R10, R6
        MUL  R10, R8
        SUB  R9, R10
        ASR  R9, 8

        MOV  R10, R6
        MUL  R10, R7
        MUL  R5, R8
        ADD  R10, R5
        ASR  R10, 8

        STX  R4, R2, R0
        ADDI R2, 1
        STX  R9, R2, R0
        ADDI R2, 1
        STX  R10, R2, R0
        SUBI R2, 2
        RET


; ============================================================
; project_vertex
; ============================================================
project_vertex:
        LDX  R4, R1, R0
        ADDI R1, 1
        LDX  R5, R1, R0
        ADDI R1, 1
        LDX  R6, R1, R0
        SUBI R1, 2

        LDI  R7, 1024
        ADD  R6, R7

        MOV  R7, R4
        SHL  R7, 8
        LDI  R8, 0
        CMPI R7, 0
        JGE  pv_sx_pos
        LDI  R8, 1
        LDI  R9, 0
        SUB  R9, R7
        MOV  R7, R9
pv_sx_pos:
        DIV  R7, R6
        CMPI R8, 0
        JEQ  pv_sx_done
        LDI  R9, 0
        SUB  R9, R7
        MOV  R7, R9
pv_sx_done:
        ADDI R7, 128

        MOV  R3, R5
        SHL  R3, 8
        LDI  R8, 0
        CMPI R3, 0
        JGE  pv_sy_pos
        LDI  R8, 1
        LDI  R9, 0
        SUB  R9, R3
        MOV  R3, R9
pv_sy_pos:
        DIV  R3, R6
        CMPI R8, 0
        JEQ  pv_sy_done
        LDI  R9, 0
        SUB  R9, R3
        MOV  R3, R9
pv_sy_done:
        ADDI R3, 96

        STX  R7, R2, R0
        ADDI R2, 1
        STX  R3, R2, R0
        SUBI R2, 1
        RET


; ============================================================
; put_pixel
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
; draw_line
; ============================================================
draw_line:
        MOV  R6, R3
        SUB  R6, R1
        LDI  R8, 1
        CMPI R6, 0
        JGE  dl_sx_done
        LDI  R8, -1
        LDI  R14, 0
        SUB  R14, R6
        MOV  R6, R14
dl_sx_done:

        MOV  R7, R4
        SUB  R7, R2
        LDI  R9, 1
        CMPI R7, 0
        JGE  dl_sy_done
        LDI  R9, -1
        LDI  R14, 0
        SUB  R14, R7
        MOV  R7, R14
dl_sy_done:

        MOV  R10, R6
        SUB  R10, R7

dl_loop:
        CALL put_pixel

        CMP  R1, R3
        JNE  dl_not_done
        CMP  R2, R4
        JEQ  dl_done
dl_not_done:

        MOV  R13, R10
        SHL  R13, 1

        MOV  R14, R13
        ADD  R14, R7
        CMPI R14, 0
        JLT  dl_skip_x
        JEQ  dl_skip_x
        SUB  R10, R7
        ADD  R1, R8
dl_skip_x:

        CMP  R13, R6
        JGE  dl_skip_y
        ADD  R10, R6
        ADD  R2, R9
dl_skip_y:

        JMP  dl_loop
dl_done:
        RET


; ============================================================
; lookup_sin / lookup_cos
; ============================================================
lookup_sin:
        LDA  R13, sin_table_addr
        LDI  R14, 255
        AND  R9, R14
        LDX  R9, R13, R9
        RET

lookup_cos:
        ADDI R9, 64
        LDI  R14, 255
        AND  R9, R14
        LDA  R13, sin_table_addr
        LDX  R9, R13, R9
        RET


; ============================================================
; Data
; ============================================================
vram_base:           .word VRAM_BASE
vram_end:            .word VRAM_END
color:               .word 0x00FF00FF
sin_table_addr:      .word sin_table
verts_addr:          .word verticies
rotated_addr:        .word rotated_verticies
projected_addr:      .word projected_verticies
edges_addr:          .word edges
angle_y_addr:        .word angle_y
angle_x_addr:        .word angle_x
last_mouse_x_addr:   .word last_mouse_x
last_mouse_y_addr:   .word last_mouse_y

angle_y:        .word 0
angle_x:        .word 0
last_mouse_x:   .word 0
last_mouse_y:   .word 0

verticies:
        .word  128
        .word  128
        .word  128
        .word -128
        .word  128
        .word  128
        .word  128
        .word -128
        .word  128
        .word  128
        .word  128
        .word -128
        .word -128
        .word -128
        .word  128
        .word -128
        .word  128
        .word -128
        .word  128
        .word -128
        .word -128
        .word -128
        .word -128
        .word -128

rotated_verticies:
        .fill 24, 0

projected_verticies:
        .fill 16, 0

edges:
        .word 0
        .word 1
        .word 1
        .word 4
        .word 4
        .word 2
        .word 2
        .word 0
        .word 3
        .word 5
        .word 5
        .word 7
        .word 7
        .word 6
        .word 6
        .word 3
        .word 0
        .word 3
        .word 1
        .word 5
        .word 2
        .word 6
        .word 4
        .word 7

sin_table:
        .word 0
        .word 6
        .word 13
        .word 19
        .word 25
        .word 31
        .word 38
        .word 44
        .word 50
        .word 56
        .word 62
        .word 68
        .word 74
        .word 80
        .word 86
        .word 92
        .word 98
        .word 104
        .word 109
        .word 115
        .word 121
        .word 126
        .word 132
        .word 137
        .word 142
        .word 147
        .word 152
        .word 157
        .word 162
        .word 167
        .word 172
        .word 177
        .word 181
        .word 185
        .word 190
        .word 194
        .word 198
        .word 202
        .word 206
        .word 209
        .word 213
        .word 216
        .word 220
        .word 223
        .word 226
        .word 229
        .word 231
        .word 234
        .word 237
        .word 239
        .word 241
        .word 243
        .word 245
        .word 247
        .word 248
        .word 250
        .word 251
        .word 252
        .word 253
        .word 254
        .word 255
        .word 255
        .word 256
        .word 256
        .word 256
        .word 256
        .word 256
        .word 255
        .word 255
        .word 254
        .word 253
        .word 252
        .word 251
        .word 250
        .word 248
        .word 247
        .word 245
        .word 243
        .word 241
        .word 239
        .word 237
        .word 234
        .word 231
        .word 229
        .word 226
        .word 223
        .word 220
        .word 216
        .word 213
        .word 209
        .word 206
        .word 202
        .word 198
        .word 194
        .word 190
        .word 185
        .word 181
        .word 177
        .word 172
        .word 167
        .word 162
        .word 157
        .word 152
        .word 147
        .word 142
        .word 137
        .word 132
        .word 126
        .word 121
        .word 115
        .word 109
        .word 104
        .word 98
        .word 92
        .word 86
        .word 80
        .word 74
        .word 68
        .word 62
        .word 56
        .word 50
        .word 44
        .word 38
        .word 31
        .word 25
        .word 19
        .word 13
        .word 6
        .word 0
        .word -6
        .word -13
        .word -19
        .word -25
        .word -31
        .word -38
        .word -44
        .word -50
        .word -56
        .word -62
        .word -68
        .word -74
        .word -80
        .word -86
        .word -92
        .word -98
        .word -104
        .word -109
        .word -115
        .word -121
        .word -126
        .word -132
        .word -137
        .word -142
        .word -147
        .word -152
        .word -157
        .word -162
        .word -167
        .word -172
        .word -177
        .word -181
        .word -185
        .word -190
        .word -194
        .word -198
        .word -202
        .word -206
        .word -209
        .word -213
        .word -216
        .word -220
        .word -223
        .word -226
        .word -229
        .word -231
        .word -234
        .word -237
        .word -239
        .word -241
        .word -243
        .word -245
        .word -247
        .word -248
        .word -250
        .word -251
        .word -252
        .word -253
        .word -254
        .word -255
        .word -255
        .word -256
        .word -256
        .word -256
        .word -256
        .word -256
        .word -255
        .word -255
        .word -254
        .word -253
        .word -252
        .word -251
        .word -250
        .word -248
        .word -247
        .word -245
        .word -243
        .word -241
        .word -239
        .word -237
        .word -234
        .word -231
        .word -229
        .word -226
        .word -223
        .word -220
        .word -216
        .word -213
        .word -209
        .word -206
        .word -202
        .word -198
        .word -194
        .word -190
        .word -185
        .word -181
        .word -177
        .word -172
        .word -167
        .word -162
        .word -157
        .word -152
        .word -147
        .word -142
        .word -137
        .word -132
        .word -126
        .word -121
        .word -115
        .word -109
        .word -104
        .word -98
        .word -92
        .word -86
        .word -80
        .word -74
        .word -68
        .word -62
        .word -56
        .word -50
        .word -44
        .word -38
        .word -31
        .word -25
        .word -19
        .word -13
        .word -6