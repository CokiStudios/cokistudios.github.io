/* =========================================================================
 * SmartView OS — Universal Assembly Core (ARM64 & x86_64)
 * ES: Primitivas de framebuffer BGRA32 para Linux ARM64/x86_64 y macOS
 * EN: Fast BGRA32 framebuffer primitives for Linux ARM64/x86_64 and macOS
 * ========================================================================= */

#if defined(__APPLE__)
#define SVSYM(name) _##name
#else
#define SVSYM(name) name
#endif

.text
.p2align 4

#if defined(__aarch64__) || defined(_M_ARM64)

/* void sv_asm_clear_bgra32(uint32_t* dst, size_t count, uint32_t bgra) */
.globl SVSYM(sv_asm_clear_bgra32)
SVSYM(sv_asm_clear_bgra32):
    cbz     x1, .Lsv_clear_done_a64
    mov     w3, w2
    bfi     x3, x2, #32, #32
.Lsv_clear_pair_a64:
    cmp     x1, #2
    b.lo    .Lsv_clear_tail_a64
    str     x3, [x0], #8
    sub     x1, x1, #2
    b       .Lsv_clear_pair_a64
.Lsv_clear_tail_a64:
    cbz     x1, .Lsv_clear_done_a64
    str     w2, [x0]
.Lsv_clear_done_a64:
    ret

/* void sv_asm_fill_rect_bgra32(uint32_t* fb, int fb_w, int fb_h, int x, int y, int w, int h, uint32_t bgra) */
.globl SVSYM(sv_asm_fill_rect_bgra32)
SVSYM(sv_asm_fill_rect_bgra32):
    cmp     w5, #0
    b.le    .Lsv_rect_done_a64
    cmp     w6, #0
    b.le    .Lsv_rect_done_a64
    add     w8, w3, w5
    cmp     w3, #0
    csel    w3, wzr, w3, lt
    cmp     w8, w1
    csel    w8, w1, w8, gt
    sub     w5, w8, w3
    cmp     w5, #0
    b.le    .Lsv_rect_done_a64
    add     w9, w4, w6
    cmp     w4, #0
    csel    w4, wzr, w4, lt
    cmp     w9, w2
    csel    w9, w2, w9, gt
    sub     w6, w9, w4
    cmp     w6, #0
    b.le    .Lsv_rect_done_a64

    sxtw    x10, w1
    sxtw    x11, w4
    sxtw    x12, w3
    mul     x11, x11, x10
    add     x11, x11, x12
    lsl     x11, x11, #2
    add     x0, x0, x11
    lsl     x10, x10, #2
.Lsv_rect_row_a64:
    mov     x13, x0
    mov     w14, w5
.Lsv_rect_col_a64:
    str     w7, [x13], #4
    subs    w14, w14, #1
    b.ne    .Lsv_rect_col_a64
    add     x0, x0, x10
    subs    w6, w6, #1
    b.ne    .Lsv_rect_row_a64
.Lsv_rect_done_a64:
    ret

/* uint64_t sv_asm_fnv1a64(const uint8_t* data, size_t len) */
.globl SVSYM(sv_asm_fnv1a64)
SVSYM(sv_asm_fnv1a64):
    movz    x2, #0x2325
    movk    x2, #0x8422, lsl #16
    movk    x2, #0x9ce4, lsl #32
    movk    x2, #0xcbf2, lsl #48
    movz    x3, #0x01b3
    movk    x3, #0x0100, lsl #32
    cbz     x1, .Lsv_fnv_done_a64
.Lsv_fnv_loop_a64:
    ldrb    w4, [x0], #1
    eor     x2, x2, x4
    mul     x2, x2, x3
    subs    x1, x1, #1
    b.ne    .Lsv_fnv_loop_a64
.Lsv_fnv_done_a64:
    mov     x0, x2
    ret

/* float sv_asm_lerp_f32(float a, float b, float t) */
.globl SVSYM(sv_asm_lerp_f32)
SVSYM(sv_asm_lerp_f32):
    fsub    s3, s1, s0
    fmadd   s0, s3, s2, s0
    ret

#elif defined(__x86_64__) || defined(_M_X64)

/* void sv_asm_clear_bgra32(uint32_t* dst, size_t count, uint32_t bgra) */
.globl SVSYM(sv_asm_clear_bgra32)
SVSYM(sv_asm_clear_bgra32):
    test    %rsi, %rsi
    jz      .Lsv_clear_done_x64
    mov     %edx, %eax
    mov     %rsi, %rcx
    cld
    rep     stosl
.Lsv_clear_done_x64:
    ret

/* void sv_asm_fill_rect_bgra32(uint32_t* fb, int fb_w, int fb_h, int x, int y, int w, int h, uint32_t bgra) */
.globl SVSYM(sv_asm_fill_rect_bgra32)
SVSYM(sv_asm_fill_rect_bgra32):
    push    %rbx
    push    %r12
    mov     24(%rsp), %r10d
    mov     32(%rsp), %eax
    test    %r9d, %r9d
    jle     .Lsv_rect_done_x64
    test    %r10d, %r10d
    jle     .Lsv_rect_done_x64

    mov     %ecx, %r11d
    add     %r9d, %r11d
    test    %ecx, %ecx
    jge     .Lsv_x0_ok_x64
    xor     %ecx, %ecx
.Lsv_x0_ok_x64:
    cmp     %esi, %r11d
    jle     .Lsv_x1_ok_x64
    mov     %esi, %r11d
.Lsv_x1_ok_x64:
    sub     %ecx, %r11d
    test    %r11d, %r11d
    jle     .Lsv_rect_done_x64

    mov     %r8d, %r12d
    add     %r10d, %r12d
    test    %r8d, %r8d
    jge     .Lsv_y0_ok_x64
    xor     %r8d, %r8d
.Lsv_y0_ok_x64:
    cmp     %edx, %r12d
    jle     .Lsv_y1_ok_x64
    mov     %edx, %r12d
.Lsv_y1_ok_x64:
    sub     %r8d, %r12d
    test    %r12d, %r12d
    jle     .Lsv_rect_done_x64

    movslq  %esi, %rsi
    movslq  %r8d, %r8
    movslq  %ecx, %rcx
    imul    %rsi, %r8
    add     %rcx, %r8
    lea     (%rdi, %r8, 4), %rbx
    shl     $2, %rsi
    cld
.Lsv_rect_row_x64:
    mov     %rbx, %rdi
    mov     %r11d, %ecx
    rep     stosl
    add     %rsi, %rbx
    dec     %r12d
    jnz     .Lsv_rect_row_x64
.Lsv_rect_done_x64:
    pop     %r12
    pop     %rbx
    ret

/* uint64_t sv_asm_fnv1a64(const uint8_t* data, size_t len) */
.globl SVSYM(sv_asm_fnv1a64)
SVSYM(sv_asm_fnv1a64):
    movabs  $0xcbf29ce484222325, %rax
    movabs  $0x00000100000001b3, %r8
    test    %rsi, %rsi
    jz      .Lsv_fnv_done_x64
.Lsv_fnv_loop_x64:
    movzbl  (%rdi), %ecx
    xor     %rcx, %rax
    imul    %r8, %rax
    inc     %rdi
    dec     %rsi
    jnz     .Lsv_fnv_loop_x64
.Lsv_fnv_done_x64:
    ret

/* float sv_asm_lerp_f32(float a, float b, float t) */
.globl SVSYM(sv_asm_lerp_f32)
SVSYM(sv_asm_lerp_f32):
    subss   %xmm0, %xmm1
    mulss   %xmm2, %xmm1
    addss   %xmm1, %xmm0
    ret

#endif

#if defined(__linux__) && defined(__ELF__)
.section .note.GNU-stack,"",@progbits
#endif
