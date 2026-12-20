bits 64
default rel

%include "core/arena.inc"

global arena__init
global arena__allocate
global arena__reset
global arena__destroy

extern platform__map_anonymous
extern platform__unmap

section .text

arena__init:
    test rdi, rdi
    jz .invalid
    test rsi, rsi
    jz .invalid
    push rbx
    sub rsp, 16
    mov rbx, rdi
    mov [rsp], rsi
    mov rdi, rsi
    call platform__map_anonymous wrt ..plt
    test rax, rax
    js .map_failed
    mov [rbx + ARENA_BASE], rax
    mov rcx, [rsp]
    mov [rbx + ARENA_CAPACITY], rcx
    mov qword [rbx + ARENA_USED], 0
    mov qword [rbx + ARENA_LAST_ERROR], 0
    add rsp, 16
    pop rbx
    xor eax, eax
    ret
.map_failed:
    mov [rbx + ARENA_LAST_ERROR], rax
    mov qword [rbx + ARENA_BASE], 0
    mov qword [rbx + ARENA_CAPACITY], 0
    mov qword [rbx + ARENA_USED], 0
    add rsp, 16
    pop rbx
    mov eax, ARENA_SYSTEM_ERROR
    ret
.invalid:
    mov eax, ARENA_INVALID
    ret

arena__allocate:
    test rdi, rdi
    jz .invalid
    mov r8, [rdi + ARENA_BASE]
    test r8, r8
    jz .invalid
    mov r10, rsi
    test rdx, rdx
    jz .invalid
    cmp rdx, ARENA_MAX_ALIGNMENT
    ja .invalid
    lea rcx, [rdx - 1]
    test rdx, rcx
    jnz .invalid
    mov r9, [rdi + ARENA_USED]
    mov r11, [rdi + ARENA_CAPACITY]
    cmp r9, r11
    ja .invalid
    add r9, rcx
    jc .invalid
    not rcx
    and r9, rcx
    cmp r9, r11
    ja .invalid
    mov rcx, r11
    sub rcx, r9
    cmp r10, rcx
    ja .invalid
    lea rax, [r8 + r9]
    test r10, r10
    jz .allocation_complete
    add r9, r10
    mov [rdi + ARENA_USED], r9
.allocation_complete:
    ret
.invalid:
    xor eax, eax
    ret

arena__reset:
    test rdi, rdi
    jz .invalid
    cmp qword [rdi + ARENA_BASE], 0
    je .invalid
    mov qword [rdi + ARENA_USED], 0
    mov qword [rdi + ARENA_LAST_ERROR], 0
    xor eax, eax
    ret
.invalid:
    mov eax, ARENA_INVALID
    ret

arena__destroy:
    test rdi, rdi
    jz .invalid
    push rbx
    mov rbx, rdi
    mov rdi, [rbx + ARENA_BASE]
    test rdi, rdi
    jz .empty
    mov rsi, [rbx + ARENA_CAPACITY]
    call platform__unmap wrt ..plt
    test rax, rax
    js .unmap_failed
.empty:
    mov qword [rbx + ARENA_BASE], 0
    mov qword [rbx + ARENA_CAPACITY], 0
    mov qword [rbx + ARENA_USED], 0
    mov qword [rbx + ARENA_LAST_ERROR], 0
    pop rbx
    xor eax, eax
    ret
.unmap_failed:
    mov [rbx + ARENA_LAST_ERROR], rax
    pop rbx
    mov eax, ARENA_SYSTEM_ERROR
    ret
.invalid:
    mov eax, ARENA_INVALID
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
