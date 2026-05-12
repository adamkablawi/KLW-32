This I have learned as of now:

- Creating an assembler by parsing string code and converting it into a program.h file to include in my virtual machine's header section
- The specifications of my virtual machine:
    - 32 bit word size
    - (Instead of 2^32 bit size ram [4GB] I do 2^30) for speed and space as all memory I use is stack allocated
    - We have 16 registers as this is what most CPUs use (not much more is needed)
    - We have a stcak pointer that points to the last (15th) register
    - We have 4 flags, helping us check equality, overflow, and signage
    - We have terminal ins and outs, mouse presses, and key holds for user experience (all memory mapped inputs and outputs)
    - We have VSYNC to ensure all displayed pixels are ready to be displayed in that specific frame
    - We have 40+ instructions
    - We have adapted Blue's Architecture, which uses an 8 step clock cycle, which do the following:
        - Rests
        - Increases program counter for program stored in ram
        - Clears the memory buffer
        - Clears the instruction register and loads instruction into memory buffer
        - Loads instruction from buffer into instruction register
        - Executes instruction steps for the next 3 subcycles
    - All opcodes are 8 bits, with instructions being a word, so the leftover 32 bits are left for playroom in temrs of whatever the instruction requires
- Coding in assembly, manipulating registers directly in the most efficient manner, user inputs through keys and mouse, looping by JMPs and using conditionals to skip various instructions (like clamping objects), manipulating individual pixels, and allocating variables/arrays using .words 
- Bresenham's algorithm for line projection in pixels
- Floating/fixed point numbers
- Design choice systems
    - Blue's architecture with 8 step clock cycle
    - Using -1 to represent non-existent objects, and the vram address to represent their existence (similar to height tracking in union find)
    - Adding time buffers in case SDL lags behind and button presses don't register

python3 asm.py __.asm program.h
cc main.c -o emu $(pkg-config --cflags --libs sdl2) -lpthread
./emu