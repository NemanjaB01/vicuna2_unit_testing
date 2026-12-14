# CMO and vector instructions behind a taken branch must not run

    .text
    .balign 4
    .global main
main:
    la              a0, vdata_start
    li              t0, 4
    vsetvli         t0, t0, e32,m1,ta,ma
    vle32.v         v1, (a0)
    li              t2, 8
.Lagain:
    prefetch.r      0(a0)
    addi            t2, t2, -1
    beqz            t2, .Lout
    vadd.vi         v1, v1, 1
    j               .Lagain
    prefetch.w      128(a0)
    cbo.zero        (a0)
.Lout:
    j               .Lnext
    cbo.zero        (a0)
    vmv.v.i         v1, 0
.Lnext:
    beqz            x0, .Lskip
    vmv.v.i         v1, 0
    prefetch.w      128(a0)
.Lskip:
    beqz            x0, .Lend
    prefetch.w      128(a0)
    vmv.v.i         v1, 0
.Lend:
    addi            a1, a0, 64
    vse32.v         v1, (a1)

    li              t6, 40
.Lwait:
    addi            t6, t6, -1
    bnez            t6, .Lwait

    la              a0, vdata_start
    la              a1, vdata_end
    j               spill_cache

    .data
    .align 10
    .global vdata_start
    .global vdata_end
vdata_start:
    .word           0x01010101, 0x02020202, 0x03030303, 0x04040404
    .word           0x05050505, 0x06060606, 0x07070707, 0x08080808
    .word           0x09090909, 0x0a0a0a0a, 0x0b0b0b0b, 0x0c0c0c0c
    .word           0x0d0d0d0d, 0x0e0e0e0e, 0x0f0f0f0f, 0x10101010
    .word           0x11111111, 0x12121212, 0x13131313, 0x14141414
    .word           0x15151515, 0x16161616, 0x17171717, 0x18181818
    .word           0x19191919, 0x1a1a1a1a, 0x1b1b1b1b, 0x1c1c1c1c
    .word           0x1d1d1d1d, 0x1e1e1e1e, 0x1f1f1f1f, 0x20202020
    .word           0x21212121, 0x22222222, 0x23232323, 0x24242424
    .word           0x25252525, 0x26262626, 0x27272727, 0x28282828
    .word           0x29292929, 0x2a2a2a2a, 0x2b2b2b2b, 0x2c2c2c2c
    .word           0x2d2d2d2d, 0x2e2e2e2e, 0x2f2f2f2f, 0x30303030
    .word           0x31313131, 0x32323232, 0x33333333, 0x34343434
    .word           0x35353535, 0x36363636, 0x37373737, 0x38383838
    .word           0x39393939, 0x3a3a3a3a, 0x3b3b3b3b, 0x3c3c3c3c
    .word           0x3d3d3d3d, 0x3e3e3e3e, 0x3f3f3f3f, 0x40404040
vdata_end:

    .align 10
    .global vref_start
    .global vref_end
vref_start:
    .word           0x01010101, 0x02020202, 0x03030303, 0x04040404
    .word           0x05050505, 0x06060606, 0x07070707, 0x08080808
    .word           0x09090909, 0x0a0a0a0a, 0x0b0b0b0b, 0x0c0c0c0c
    .word           0x0d0d0d0d, 0x0e0e0e0e, 0x0f0f0f0f, 0x10101010
    .word           0x01010108, 0x02020209, 0x0303030a, 0x0404040b
    .word           0x15151515, 0x16161616, 0x17171717, 0x18181818
    .word           0x19191919, 0x1a1a1a1a, 0x1b1b1b1b, 0x1c1c1c1c
    .word           0x1d1d1d1d, 0x1e1e1e1e, 0x1f1f1f1f, 0x20202020
    .word           0x21212121, 0x22222222, 0x23232323, 0x24242424
    .word           0x25252525, 0x26262626, 0x27272727, 0x28282828
    .word           0x29292929, 0x2a2a2a2a, 0x2b2b2b2b, 0x2c2c2c2c
    .word           0x2d2d2d2d, 0x2e2e2e2e, 0x2f2f2f2f, 0x30303030
    .word           0x31313131, 0x32323232, 0x33333333, 0x34343434
    .word           0x35353535, 0x36363636, 0x37373737, 0x38383838
    .word           0x39393939, 0x3a3a3a3a, 0x3b3b3b3b, 0x3c3c3c3c
    .word           0x3d3d3d3d, 0x3e3e3e3e, 0x3f3f3f3f, 0x40404040
vref_end:
