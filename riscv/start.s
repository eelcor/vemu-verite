# Start van een programma op een kale RISC-V (rv32imfd): stapel, kommagetallen aan, nulgeheugen wissen, main.
        .section .text.start
        .globl _start
_start: la      sp, _stapel
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop
        li      t0, 0x6000              # mstatus.FS: rekenen met kommagetallen
        csrs    mstatus, t0
        csrwi   fcsr, 0
        li      t0, 7                   # rdcycle en rdinstret ook zonder machinestand
        csrw    mcounteren, t0
        la      t0, fout
        csrw    mtvec, t0
        la      t0, __bss_start
        la      t1, __bss_end
1:      bgeu    t0, t1, 2f
        sw      zero, 0(t0)
        addi    t0, t0, 4
        j       1b
2:      call    main
        call    exit
        .balign 4
fout:   csrr    a0, mcause
        csrr    a1, mepc
        csrr    a2, mtval
        mv      a3, ra
        la      sp, _stapel
        call    rv_fout
1:      j       1b

        .globl  semihost                # semihost(opdracht, blok): praten met QEMU
        .balign 16
semihost:
        .option push
        .option norvc
        slli    x0, x0, 0x1f
        ebreak
        srai    x0, x0, 7
        .option pop
        ret

        .globl  setjmp
setjmp: sw ra,0(a0); sw sp,4(a0); sw s0,8(a0); sw s1,12(a0); sw s2,16(a0); sw s3,20(a0); sw s4,24(a0); sw s5,28(a0)
        sw s6,32(a0); sw s7,36(a0); sw s8,40(a0); sw s9,44(a0); sw s10,48(a0); sw s11,52(a0)
        fsd fs0,56(a0); fsd fs1,64(a0); fsd fs2,72(a0); fsd fs3,80(a0); fsd fs4,88(a0); fsd fs5,96(a0)
        fsd fs6,104(a0); fsd fs7,112(a0); fsd fs8,120(a0); fsd fs9,128(a0); fsd fs10,136(a0); fsd fs11,144(a0)
        li a0,0; ret
        .globl  longjmp
longjmp: lw ra,0(a0); lw sp,4(a0); lw s0,8(a0); lw s1,12(a0); lw s2,16(a0); lw s3,20(a0); lw s4,24(a0); lw s5,28(a0)
        lw s6,32(a0); lw s7,36(a0); lw s8,40(a0); lw s9,44(a0); lw s10,48(a0); lw s11,52(a0)
        fld fs0,56(a0); fld fs1,64(a0); fld fs2,72(a0); fld fs3,80(a0); fld fs4,88(a0); fld fs5,96(a0)
        fld fs6,104(a0); fld fs7,112(a0); fld fs8,120(a0); fld fs9,128(a0); fld fs10,136(a0); fld fs11,144(a0)
        mv a0,a1; bnez a0,1f; li a0,1
1:      ret
