    LDI R1, 5
    LDI R2, 7
    ADD R1, R2
    CMPI R1, 12
    JEQ skip
    LDI R3, 1
skip: HLT