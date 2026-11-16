; ============================================================
; KLW-32 Rotating Wireframe Cube — final
; ============================================================
; R0       always 0 (never written)
; R1-R3    arguments / return values
; R4-R10   caller-saved scratch (subroutines may clobber freely)
; R11-R12  callee-saved (subroutines must preserve)
; R13-R14  internal helper scratch (used by helpers like put_pixel, lookup)
; R15      stack pointer (SP)
; ============================================================

LDI  R0, 0

; ============================================================
; Frame loop
; ============================================================
; R0   always 0
; R11  vertex/edge index (callee-saved, so survives across CALLs)
; R12  computed offset (also callee-saved)
; R4-R10  used as scratch between calls (no expectation they survive)
; ============================================================

frame:
        CALL clear

        ; ---- rotate all 8 vertices: Y axis, then X axis ----
        ; angle_y is in memory at angle_y label
        ; we read it once into R11 (callee-saved across CALLs)
        LDA  R11, angle_y_addr
        LDX  R11, R11, R0              ; R11 = current angle_y

        LDI  R12, 0                    ; R12 = vertex index
rot_y_loop:
        CMPI R12, 8
        JGE  rot_y_done

        ; offset into 3D arrays = R12 * 3
        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12                   ; R4 = R12 * 3

        LDA  R1, verts_addr
        ADD  R1, R4                    ; R1 = &verticies[i]
        LDA  R2, rotated_addr
        ADD  R2, R4                    ; R2 = &rotated[i]
        MOV  R3, R11                   ; R3 = angle_y
        CALL rotate_vertex_y

        ADDI R12, 1
        JMP  rot_y_loop
rot_y_done:

        ; ---- rotate around X axis (in-place: rotated -> rotated) ----
        LDA  R11, angle_x_addr
        LDX  R11, R11, R0              ; R11 = current angle_x

        LDI  R12, 0
rot_x_loop:
        CMPI R12, 8
        JGE  rot_x_done

        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12                   ; R4 = R12 * 3

        LDA  R1, rotated_addr
        ADD  R1, R4
        LDA  R2, rotated_addr
        ADD  R2, R4
        MOV  R3, R11
        CALL rotate_vertex_x

        ADDI R12, 1
        JMP  rot_x_loop
rot_x_done:

        ; ---- project all 8 vertices ----
        LDI  R12, 0
proj_loop:
        CMPI R12, 8
        JGE  proj_done

        MOV  R4, R12
        SHL  R4, 1
        ADD  R4, R12                   ; R4 = R12 * 3 (input offset)

        LDA  R1, rotated_addr
        ADD  R1, R4

        MOV  R4, R12
        SHL  R4, 1                     ; R4 = R12 * 2 (output offset)
        LDA  R2, projected_addr
        ADD  R2, R4

        CALL project_vertex

        ADDI R12, 1
        JMP  proj_loop
proj_done:

        ; ---- draw all 12 edges ----
        LDI  R11, 0
edge_loop:
        CMPI R11, 12
        JGE  edge_done

        MOV  R12, R11
        SHL  R12, 1                    ; R12 = R11 * 2 (edge offset)
        LDA  R4, edges_addr
        LDX  R5, R4, R12               ; R5 = vertex_a
        ADDI R12, 1
        LDX  R6, R4, R12               ; R6 = vertex_b

        ; load projected[a].x, .y
        MOV  R7, R5
        SHL  R7, 1
        LDA  R8, projected_addr
        LDX  R1, R8, R7
        ADDI R7, 1
        LDX  R2, R8, R7

        ; load projected[b].x, .y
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

        ; advance angles
        LDA  R4, angle_y_addr
        LDX  R5, R4, R0
        ADDI R5, 2
        STX  R5, R4, R0

        LDA  R4, angle_x_addr
        LDX  R5, R4, R0
        ADDI R5, 1
        STX  R5, R4, R0

        JMP  frame


; ============================================================
; clear: zero all VRAM
; ============================================================
; R13  walking VRAM pointer
; R14  VRAM end address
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
; rotate_vertex_y: rotate around Y axis
; ============================================================
; R1   in_addr (input, preserved)
; R2   out_addr (input, preserved)
; R3   angle (input, preserved)
; R4   x (loaded from input vertex)
; R5   y
; R6   z
; R7   cos(angle) (after lookup)
; R8   sin(angle) (after lookup)
; R9   intermediate (e.g. new_x being computed) and lookup arg/return
; R10  intermediate (e.g. new_z being computed)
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

        ; new_x = (x*cos + z*sin) >> 8
        MOV  R9, R4
        MUL  R9, R7
        MOV  R10, R6
        MUL  R10, R8
        ADD  R9, R10
        ASR  R9, 8

        ; new_z = (z*cos - x*sin) >> 8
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
; rotate_vertex_x: rotate around X axis
; ============================================================
; R1   in_addr (input, preserved)
; R2   out_addr (input, preserved)
; R3   angle (input, preserved)
; R4   x (loaded from input vertex)
; R5   y
; R6   z
; R7   cos(angle) (after lookup)
; R8   sin(angle) (after lookup)
; R9   intermediate (e.g. new_x being computed) and lookup arg/return
; R10  intermediate (e.g. new_z being computed)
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

        ; new_y = (y*cos - z*sin) >> 8
        MOV  R9, R5
        MUL  R9, R7
        MOV  R10, R6
        MUL  R10, R8
        SUB  R9, R10
        ASR  R9, 8

        ; new_z = (y*sin + z*cos) >> 8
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
; project_vertex: 3D -> 2D, with manual signed division
; ============================================================
; R1   in_addr (input)
; R2   out_addr (input)
; R3   reused as scratch for computing sy
; R4   x (loaded from rotated vertex)
; R5   y
; R6   z+d (after offset)
; R7   intermediate sx
; R8   sign flag (0 = positive result, 1 = negative)
; R9   negation scratch
; ============================================================


project_vertex:

        LDX  R4, R1, R0
        ADDI R1, 1
        LDX  R5, R1, R0
        ADDI R1, 1
        LDX  R6, R1, R0
        SUBI R1, 2

        LDI  R7, 1024
        ADD  R6, R7                    ; R6 = z + d

        ; sx = (x*256) / (z+d) + 128, signed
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

        ; sy = (y*256) / (z+d) + 96, signed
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
; put_pixel (with clipping)
; ============================================================
; R1   x (input, preserved)
; R2   y (input, preserved)
; R5   color (input, preserved)
; R13  scratch (computes y*256 + x, then full address)
; R14  VRAM_BASE
; ============================================================

put_pixel:

        CMPI R1, 0
        JLT  pp_skip
        CMPI R1, 256
        JGE  pp_skip             ; 0 <= x < 256

        CMPI R2, 0
        JLT  pp_skip
        CMPI R2, 192
        JGE  pp_skip             ; 0 <= y < 192

        MOV  R13, R2     
        SHL  R13, 8
        ADD  R13, R1
        LDA  R14, vram_base
        ADD  R13, R14
        STX  R5, R13, R0         ; draw it at x + vram_base + y*256
        
        pp_skip:
        RET


; ============================================================
; draw_line: Bresenham
; ============================================================
; R1   x0 (input, walks during loop)
; R2   y0 (input, walks during loop)
; R3   x1 (input, target)
; R4   y1 (input, target)
; R5   color (input, passed to put_pixel)
; R6   dx
; R7   dy
; R8   sx (+1 or -1)
; R9   sy (+1 or -1)
; R10  err
; R13  e2 = err * 2 (recomputed each iteration)
; R14  scratch (negation, comparison helper)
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
        MOV  R6, R14            ; Computes dx = abs(x1 - x0), sx is signage
        dl_sx_done:

        MOV  R7, R4
        SUB  R7, R2
        LDI  R9, 1
        CMPI R7, 0
        JGE  dl_sy_done
        LDI  R9, -1
        LDI  R14, 0
        SUB  R14, R7
        MOV  R7, R14            ; Computes dy = abs(y1 - y0), sy is signage
        dl_sy_done:

        MOV  R10, R6            ; Computes err = dx - dy
        SUB  R10, R7

        dl_loop:
        CALL put_pixel          ; Places colored pixel at (x0, y0)
        CMP  R1, R3
        JNE  dl_not_done        
        CMP  R2, R4
        JEQ  dl_done            ; if !(x0 == x1 && y0 == y1), go to the not done loop

        dl_not_done:
        MOV  R13, R10
        SHL  R13, 1             ; e2 = err * 2
        MOV  R14, R13
        ADD  R14, R7            ; e2 += dy
        CMPI R14, 0
        JLT  dl_skip_x
        JEQ  dl_skip_x          ; if e2 <= 0 skip
        SUB  R10, R7            ; else err -= dy
        ADD  R1, R8             ; step x0 by sx
        
        dl_skip_x:
        CMP  R13, R6 
        JGE  dl_skip_y          ; if e2 >= dx
        ADD  R10, R6            ; else err += dx
        ADD  R2, R9             ; step dy by sy
        
        dl_skip_y:
        JMP  dl_loop
        
        dl_done:
        RET


; ============================================================
; lookup_sin / lookup_cos
; ============================================================
; R9   angle (input) AND sine/cosine result (output) — same register
; R13  sin_table base address
; R14  255 mask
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

vram_base:        .word VRAM_BASE
vram_end:         .word VRAM_END
color:            .word 0x00FF00FF
sin_table_addr:   .word sin_table
verts_addr:       .word verticies
rotated_addr:     .word rotated_verticies
projected_addr:   .word projected_verticies
edges_addr:       .word edges
angle_y_addr:     .word angle_y
angle_x_addr:     .word angle_x

angle_y:          .word 0
angle_x:          .word 0

verticies:
        ; (1,1,1)
        .word  128
        .word  128
        .word  128
        ; (-1,1,1)
        .word -128
        .word  128
        .word  128
        ; (1,-1,1)
        .word  128
        .word -128
        .word  128
        ; (1,1,-1)
        .word  128
        .word  128
        .word -128
        ; (-1,-1,1)
        .word -128
        .word -128
        .word  128
        ; (-1,1,-1)
        .word -128
        .word  128
        .word -128
        ; (1,-1,-1)
        .word  128
        .word -128
        .word -128
        ; (-1,-1,-1)
        .word -128
        .word -128
        .word -128

rotated_verticies:
        .fill 24, 0

projected_verticies:
        .fill 16, 0

edges:
        ; (0-1)
        .word 0
        .word 1
        ; (1-4)
        .word 1
        .word 4
        ; (4-2)
        .word 4
        .word 2
        ; (2-0)
        .word 2
        .word 0
        ; (3-5)
        .word 3
        .word 5
        ; (5-7)
        .word 5
        .word 7
        ; (7-6)
        .word 7
        .word 6
        ; (6-3)
        .word 6
        .word 3
        ; (0-3)
        .word 0
        .word 3
        ; (1-5)
        .word 1
        .word 5
        ; (2-6)
        .word 2
        .word 6
        ; (4-7)
        .word 4
        .word 7

; Remember, we use fixed point where 256 == 1 so we have:
; sin_table == [rounded(sin(2π * i / 256)) * 256 for i in range(256)]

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