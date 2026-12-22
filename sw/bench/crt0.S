# crt0.S - start-up code for the C benchmarks.
# Sets the stack pointer, calls main(), then reports through TOHOST:
#   main() returns 0  -> write 1 (PASS)
#   main() returns n  -> write (n << 1) | 1 (FAIL, case n)

    .section .text.init
    .globl _start
_start:
    la    sp, _stack_top
    call  main
    li    t0, 0x00010000        # TOHOST
    bnez  a0, 1f
    li    t1, 1
    sw    t1, 0(t0)
    j     2f
1:  slli  t1, a0, 1
    ori   t1, t1, 1
    sw    t1, 0(t0)
2:  j     2b
