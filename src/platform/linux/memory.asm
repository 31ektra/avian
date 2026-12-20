bits 64
default rel

%include "platform/linux_x86_64.inc"

global platform__map_anonymous
global platform__unmap

section .text

platform__map_anonymous:
    test rdi, rdi
    jz .invalid
    mov rsi, rdi
    xor edi, edi
    mov edx, LINUX_PROT_READ_WRITE
    mov r10d, LINUX_MAP_PRIVATE_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, LINUX_SYS_MMAP
    syscall
    ret
.invalid:
    mov rax, -22
    ret

platform__unmap:
    test rdi, rdi
    jz .invalid
    test rsi, rsi
    jz .invalid
    mov eax, LINUX_SYS_MUNMAP
    syscall
    ret
.invalid:
    mov rax, -22
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
