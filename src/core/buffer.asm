bits 64
default rel

%include "core/arena.inc"
%include "core/buffer.inc"

global buffer__init
global buffer__reserve
global buffer__append
global buffer__clear

extern arena__allocate

section .text

buffer__init:
    test rdi, rdi
    jz .invalid
    test rsi, rsi
    jz .invalid
    cmp qword [rsi + ARENA_BASE], 0
    je .invalid
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov qword [rbx + BUFFER_DATA], 0
    mov qword [rbx + BUFFER_LENGTH], 0
    mov qword [rbx + BUFFER_CAPACITY], 0
    mov [rbx + BUFFER_ARENA], r12
    test r13, r13
    jz .init_success
    mov rdi, r12
    mov rsi, r13
    mov edx, BUFFER_ALIGNMENT
    call arena__allocate wrt ..plt
    test rax, rax
    jz .out_of_memory
    mov [rbx + BUFFER_DATA], rax
    mov [rbx + BUFFER_CAPACITY], r13
.init_success:
    pop r13
    pop r12
    pop rbx
    xor eax, eax
    ret
.out_of_memory:
    pop r13
    pop r12
    pop rbx
    mov eax, BUFFER_OUT_OF_MEMORY
    ret
.invalid:
    mov eax, BUFFER_INVALID
    ret

buffer__reserve:
    test rdi, rdi
    jz .invalid
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov rax, [rbx + BUFFER_LENGTH]
    mov r13, [rbx + BUFFER_CAPACITY]
    cmp rax, r13
    ja .invalid_cleanup
    mov rdi, [rbx + BUFFER_ARENA]
    test rdi, rdi
    jz .invalid_cleanup
    cmp qword [rdi + ARENA_BASE], 0
    je .invalid_cleanup
    mov rax, [rbx + BUFFER_DATA]
    test r13, r13
    jz .reserve_empty_state
    test rax, rax
    jz .invalid_cleanup
    jmp .reserve_state_valid
.reserve_empty_state:
    test rax, rax
    jnz .invalid_cleanup
.reserve_state_valid:
    cmp r12, r13
    jbe .already_sufficient
    test r13, r13
    jnz .grow_existing
    mov r13, BUFFER_INITIAL_CAPACITY
    jmp .grow_check
.grow_existing:
    cmp r13, BUFFER_INITIAL_CAPACITY
    jae .grow_check
    mov r13, BUFFER_INITIAL_CAPACITY
.grow_check:
    cmp r13, r12
    jae .allocate_new
    mov rax, r13
    shl rax, 1
    jnc .store_growth
    mov r13, r12
    jmp .grow_check
.store_growth:
    test rax, rax
    jz .use_required
    mov r13, rax
    jmp .grow_check
.use_required:
    mov r13, r12
    jmp .grow_check
.allocate_new:
    mov rdi, [rbx + BUFFER_ARENA]
    mov rsi, r13
    mov edx, BUFFER_ALIGNMENT
    call arena__allocate wrt ..plt
    test rax, rax
    jz .out_of_memory
    mov [rsp], rax
    mov rcx, [rbx + BUFFER_LENGTH]
    test rcx, rcx
    jz .publish_new
    mov rdi, [rsp]
    mov rsi, [rbx + BUFFER_DATA]
    cld
    rep movsb
.publish_new:
    mov rax, [rsp]
    mov [rbx + BUFFER_DATA], rax
    mov [rbx + BUFFER_CAPACITY], r13
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    xor eax, eax
    ret
.already_sufficient:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    xor eax, eax
    ret
.out_of_memory:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    mov eax, BUFFER_OUT_OF_MEMORY
    ret
.invalid_cleanup:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
.invalid:
    mov eax, BUFFER_INVALID
    ret

buffer__append:
    test rdi, rdi
    jz .invalid
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [rbx + BUFFER_LENGTH]
    mov r15, [rbx + BUFFER_DATA]
    mov rax, [rbx + BUFFER_CAPACITY]
    cmp r14, rax
    ja .invalid_cleanup
    mov rdi, [rbx + BUFFER_ARENA]
    test rdi, rdi
    jz .invalid_cleanup
    cmp qword [rdi + ARENA_BASE], 0
    je .invalid_cleanup
    test rax, rax
    jz .append_empty_state
    test r15, r15
    jz .invalid_cleanup
    jmp .append_state_valid
.append_empty_state:
    test r15, r15
    jnz .invalid_cleanup
.append_state_valid:
    mov qword [rsp], -1
    test r13, r13
    jz .success
    test r12, r12
    jz .invalid_cleanup
    mov rax, r14
    add rax, r13
    jc .overflow
    mov [rsp + 8], rax
    test r15, r15
    jz .reserve
    mov rcx, r12
    add rcx, r13
    jc .overflow
    mov rdx, r15
    add rdx, [rbx + BUFFER_CAPACITY]
    jc .invalid_cleanup
    cmp r12, rdx
    jae .reserve
    cmp rcx, r15
    jbe .reserve
    cmp r12, r15
    jb .invalid_cleanup
    mov rdx, r12
    sub rdx, r15
    cmp rdx, r14
    jae .invalid_cleanup
    mov rsi, r15
    add rsi, r14
    jc .invalid_cleanup
    cmp rcx, rsi
    ja .invalid_cleanup
    mov [rsp], rdx
.reserve:
    mov rdi, rbx
    mov rsi, [rsp + 8]
    call buffer__reserve
    test eax, eax
    jnz .reserve_failed
    cmp qword [rsp], -1
    je .external_source
    mov r12, [rbx + BUFFER_DATA]
    add r12, [rsp]
.external_source:
    mov rdi, [rbx + BUFFER_DATA]
    add rdi, r14
    mov rsi, r12
    mov rcx, r13
    cld
    rep movsb
    mov rax, [rsp + 8]
    mov [rbx + BUFFER_LENGTH], rax
.success:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    xor eax, eax
    ret
.reserve_failed:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.overflow:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov eax, BUFFER_OVERFLOW
    ret
.invalid_cleanup:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.invalid:
    mov eax, BUFFER_INVALID
    ret

buffer__clear:
    test rdi, rdi
    jz .invalid
    mov qword [rdi + BUFFER_LENGTH], 0
    xor eax, eax
    ret
.invalid:
    mov eax, BUFFER_INVALID
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
