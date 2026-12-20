bits 64
default rel

%include "lexer.inc"

global lexer__init
global lexer__next

section .text

lexer__init:
    test rdi, rdi
    jz .init_invalid
    mov dword [rdi + LEXER_ERROR_CODE], 0
    mov dword [rdi + LEXER_RESERVED], 0
    test rsi, rsi
    jnz .init_valid
    test rdx, rdx
    jnz .init_source_invalid
.init_valid:
    cmp rdx, LEXER_MAX_SOURCE_LENGTH
    ja .init_source_too_large
    mov rax, rsi
    add rax, rdx
    jc .init_source_invalid
    mov [rdi + LEXER_SOURCE], rsi
    mov [rdi + LEXER_LENGTH], rdx
    mov qword [rdi + LEXER_OFFSET], 0
    mov dword [rdi + LEXER_LINE], 1
    mov dword [rdi + LEXER_COLUMN], 1
    xor eax, eax
    ret
.init_source_too_large:
    mov dword [rdi + LEXER_ERROR_CODE], LEXER_ERROR_SOURCE_TOO_LARGE
    mov eax, LEXER_STATUS_ERROR
    ret
.init_source_invalid:
    mov dword [rdi + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_SOURCE
.init_invalid:
    mov eax, LEXER_STATUS_ERROR
    ret

lexer__next:
    test rdi, rdi
    jz .next_invalid
    test rsi, rsi
    jnz .next_valid
    mov dword [rdi + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_SOURCE
    mov eax, LEXER_STATUS_ERROR
    ret
.next_valid:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r8, rdi
    mov r9, rsi
    mov r10, [r8 + LEXER_SOURCE]
    mov r11, [r8 + LEXER_OFFSET]
    mov r13, [r8 + LEXER_LENGTH]
    mov edx, [r8 + LEXER_LINE]
    mov ecx, [r8 + LEXER_COLUMN]
    test r10, r10
    jnz .source_valid
    test r13, r13
    jnz .invalid_source_state
.source_valid:
    cmp r13, LEXER_MAX_SOURCE_LENGTH
    ja .invalid_source_state
    mov rax, r10
    add rax, r13
    jc .invalid_source_state
    cmp r11, r13
    ja .invalid_source_state
    test edx, edx
    jz .invalid_source_state
    test ecx, ecx
    jz .invalid_source_state
    cmp edx, LEXER_MAX_LINE
    ja .invalid_source_state
    cmp ecx, LEXER_MAX_COLUMN
    ja .invalid_source_state
    mov rax, r11
    inc rax
    cmp rdx, rax
    ja .invalid_source_state
    mov rax, r11
    shl rax, 2
    inc rax
    cmp rcx, rax
    ja .invalid_source_state
    mov dword [r8 + LEXER_ERROR_CODE], 0

.skip_space:
    cmp r11, r13
    jae .emit_eof

    movzx ebx, byte [r10 + r11]
    cmp bl, 32
    je .space
    cmp bl, 9
    je .tab
    cmp bl, 13
    je .carriage_return
    cmp bl, 10
    je .emit_newline
    cmp bl, '/'
    jne .begin_token

    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .begin_token
    movzx ebx, byte [r10 + rsi]
    cmp bl, '/'
    je .slash_line_comment
    cmp bl, '*'
    je .block_comment
    movzx ebx, byte [r10 + r11]
    jmp .begin_token

.slash_line_comment:
    lea rsi, [r11 + 2]
    cmp rsi, r13
    jae .line_comment
    cmp byte [r10 + rsi], '/'
    je .doc_comment
    jmp .line_comment

.doc_comment:
    mov r12, r11
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    add r11, 3
    add ecx, 3
.doc_comment_loop:
    cmp r11, r13
    jae .doc_comment_done
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .doc_comment_done
    cmp bl, 13
    je .doc_comment_done
    cmp bl, 9
    je .doc_comment_tab
    inc r11
    inc ecx
    jmp .doc_comment_loop
.doc_comment_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .doc_comment_loop
.doc_comment_done:
    mov dword [r9 + TOKEN_KIND], TOKEN_DOC_COMMENT
    mov dword [r9 + TOKEN_FLAGS], 0
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    jmp .save_token

.space:
    inc r11
    inc ecx
    jmp .skip_space

.tab:
    inc r11
    mov ebx, ecx
    dec ebx
    and ebx, 3
    add ecx, 4
    sub ecx, ebx
    jmp .skip_space

.carriage_return:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .emit_newline
    cmp byte [r10 + rsi], 10
    je .carriage_return_crlf
    jmp .emit_newline
.carriage_return_crlf:
    mov dword [r9 + TOKEN_KIND], TOKEN_NEWLINE
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 2
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    add r11, 2
    inc edx
    mov ecx, 1
    jmp .save_token

.line_comment:
    add r11, 2
    add ecx, 2
.line_comment_loop:
    cmp r11, r13
    jae .skip_space
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .skip_space
    cmp bl, 13
    je .line_comment_carriage
    cmp bl, 9
    je .line_comment_tab
    inc r11
    inc ecx
    jmp .line_comment_loop
.line_comment_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .line_comment_loop
.line_comment_carriage:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .line_comment_standalone_cr
    cmp byte [r10 + rsi], 10
    je .line_comment_crlf
.line_comment_standalone_cr:
    mov dword [r9 + TOKEN_KIND], TOKEN_NEWLINE
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 1
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    inc r11
    inc edx
    mov ecx, 1
    jmp .save_token
.line_comment_crlf:
    mov dword [r9 + TOKEN_KIND], TOKEN_NEWLINE
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 2
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    add r11, 2
    inc edx
    mov ecx, 1
    jmp .save_token

.block_comment:
    mov r12, r11
    mov r14d, edx
    mov r15d, ecx
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov dword [r9 + TOKEN_FLAGS], 0
    mov esi, 1
    add r11, 2
    add ecx, 2
.block_comment_loop:
    cmp r11, r13
    jae .unterminated_comment
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .block_comment_newline
    cmp bl, 13
    je .block_comment_carriage
    cmp bl, '/'
    je .block_comment_maybe_open
    cmp bl, '*'
    je .block_comment_maybe_close
    jmp .block_comment_advance
.block_comment_maybe_open:
    lea rax, [r11 + 1]
    cmp rax, r13
    jae .block_comment_advance
    cmp byte [r10 + rax], '*'
    jne .block_comment_advance
    inc esi
    add r11, 2
    add ecx, 2
    jmp .block_comment_loop
.block_comment_maybe_close:
    lea rax, [r11 + 1]
    cmp rax, r13
    jae .block_comment_advance
    cmp byte [r10 + rax], '/'
    jne .block_comment_advance
    dec esi
    add r11, 2
    add ecx, 2
    test esi, esi
    jz .block_comment_end
    jmp .block_comment_loop
.block_comment_advance:
    cmp bl, 9
    je .block_comment_tab
    inc r11
    inc ecx
    jmp .block_comment_loop
.block_comment_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .block_comment_loop
.block_comment_carriage:
    lea rax, [r11 + 1]
    cmp rax, r13
    jae .block_comment_newline
    cmp byte [r10 + rax], 10
    je .block_comment_crlf
    jmp .block_comment_newline
.block_comment_crlf:
    cmp dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_COMMENT_NEWLINE
    je .block_comment_crlf_advance
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov qword [r9 + TOKEN_LENGTH], 2
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_COMMENT_NEWLINE
.block_comment_crlf_advance:
    add r11, 2
    inc edx
    mov ecx, 1
    jmp .block_comment_loop
.block_comment_newline:
    cmp dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_COMMENT_NEWLINE
    je .block_comment_newline_advance
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov qword [r9 + TOKEN_LENGTH], 1
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_COMMENT_NEWLINE
.block_comment_newline_advance:
    inc r11
    inc edx
    mov ecx, 1
    jmp .block_comment_loop
.block_comment_end:
    cmp dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_COMMENT_NEWLINE
    je .emit_comment_newline
    jmp .skip_space
.emit_comment_newline:
    mov dword [r9 + TOKEN_KIND], TOKEN_NEWLINE
    mov dword [r9 + TOKEN_FLAGS], 0
    jmp .save_token

.emit_newline:
    mov dword [r9 + TOKEN_KIND], TOKEN_NEWLINE
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 1
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    inc r11
    inc edx
    mov ecx, 1
    jmp .save_token

.begin_token:
    mov r12, r11
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov dword [r9 + TOKEN_FLAGS], 0

    cmp bl, 32
    jb .invalid_byte
    cmp bl, 127
    jae .invalid_byte
    cmp bl, 'f'
    je .check_string_prefix
    cmp bl, 'r'
    je .check_string_prefix
    cmp bl, 'b'
    je .check_string_prefix
    cmp bl, '"'
    je .string_start
    cmp bl, 39
    je .character_start

    cmp bl, '0'
    jb .check_identifier_start
    cmp bl, '9'
    jbe .number_start

.check_identifier_start:
    cmp bl, 'A'
    jb .check_lower_start
    cmp bl, 'Z'
    jbe .identifier_start
.check_lower_start:
    cmp bl, 'a'
    jb .check_underscore_start
    cmp bl, 'z'
    jbe .identifier_start
.check_underscore_start:
    cmp bl, '_'
    je .identifier_start
    jmp .symbol_start

.check_string_prefix:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .identifier_start
    movzx ebx, byte [r10 + rsi]
    cmp bl, '"'
    je .prefixed_string
    cmp byte [r10 + rsi], 39
    je .prefixed_character
    jmp .identifier_start

.prefixed_string:
    cmp byte [r10 + r11], 'f'
    jne .prefix_raw_check
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_FORMATTED
    jmp .string_prefix_scan
.prefix_raw_check:
    cmp byte [r10 + r11], 'r'
    jne .prefix_byte_check
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_RAW
    jmp .string_prefix_scan
.prefix_byte_check:
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_BYTE
.string_prefix_scan:
    inc r11
    inc ecx
    jmp .string_start

.prefixed_character:
    cmp byte [r10 + r11], 'b'
    jne .identifier_start
    mov dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_BYTE
    inc r11
    inc ecx
    jmp .character_start

.identifier_start:
    inc r11
    inc ecx
.identifier_loop:
    cmp r11, r13
    jae .identifier_done
    movzx ebx, byte [r10 + r11]
    cmp bl, 'A'
    jb .identifier_lower
    cmp bl, 'Z'
    jbe .identifier_advance
.identifier_lower:
    cmp bl, 'a'
    jb .identifier_digit
    cmp bl, 'z'
    jbe .identifier_advance
.identifier_digit:
    cmp bl, '0'
    jb .identifier_underscore
    cmp bl, '9'
    jbe .identifier_advance
.identifier_underscore:
    cmp bl, '_'
    jne .identifier_done
.identifier_advance:
    inc r11
    inc ecx
    jmp .identifier_loop
.identifier_done:
    mov dword [r9 + TOKEN_KIND], TOKEN_IDENTIFIER
    jmp .emit_span

.number_start:
    movzx ebx, byte [r10 + r11]
    inc r11
    inc ecx
    mov r14d, 0
    mov r15d, 1
    cmp bl, '0'
    jne .number_digits
    cmp r11, r13
    jae .number_digits
    movzx ebx, byte [r10 + r11]
    cmp bl, 'x'
    je .number_hex_prefix
    cmp bl, 'X'
    je .number_hex_prefix
    cmp bl, 'b'
    je .number_binary_prefix
    cmp bl, 'B'
    je .number_binary_prefix
    cmp bl, 'o'
    je .number_octal_prefix
    cmp bl, 'O'
    je .number_octal_prefix
    jmp .number_digits
.number_hex_prefix:
    mov r14d, 16
    jmp .number_base_prefix
.number_binary_prefix:
    mov r14d, 2
    jmp .number_base_prefix
.number_octal_prefix:
    mov r14d, 8
.number_base_prefix:
    inc r11
    inc ecx
    xor r15d, r15d
.number_base_loop:
    cmp r11, r13
    jae .number_base_done
    movzx ebx, byte [r10 + r11]
    cmp bl, '_'
    je .number_base_separator
    cmp bl, '0'
    jb .number_base_alpha
    cmp bl, '9'
    ja .number_base_alpha
    movzx eax, bl
    sub eax, '0'
    cmp eax, r14d
    jae .invalid_base_digit
    jmp .number_base_digit
.number_base_alpha:
    cmp bl, 'A'
    jb .number_base_lower
    cmp bl, 'Z'
    ja .number_base_lower
    cmp bl, 'F'
    ja .number_base_not_digit
    movzx eax, bl
    sub eax, 'A' - 10
    jmp .number_base_check_digit
.number_base_lower:
    cmp bl, 'a'
    jb .number_base_not_digit
    cmp bl, 'f'
    ja .number_base_not_digit
    movzx eax, bl
    sub eax, 'a' - 10
.number_base_check_digit:
    cmp eax, r14d
    jae .number_base_not_digit
.number_base_digit:
    mov r15d, 1
    inc r11
    inc ecx
    jmp .number_base_loop
.number_base_separator:
    test r15d, r15d
    jz .invalid_number
    xor r15d, r15d
    inc r11
    inc ecx
    jmp .number_base_loop
.number_base_not_digit:
    test r15d, r15d
    jz .invalid_base_digit
    cmp bl, 'i'
    je .number_base_suffix
    cmp bl, 'u'
    je .number_base_suffix
    cmp bl, 'f'
    je .number_base_suffix
    cmp bl, 'A'
    jb .number_base_punctuation
    cmp bl, 'Z'
    jbe .invalid_base_digit
    cmp bl, 'a'
    jb .number_base_punctuation
    cmp bl, 'z'
    jbe .invalid_base_digit
.number_base_punctuation:
.number_base_suffix:
    xor r14d, r14d
    jmp .number_suffix
.number_base_done:
    test r15d, r15d
    jz .invalid_number
    xor r14d, r14d
    jmp .number_done
.number_digits:
    cmp r11, r13
    jae .number_done
    movzx ebx, byte [r10 + r11]
    cmp bl, '0'
    jb .number_decimal_check
    cmp bl, '9'
    ja .number_decimal_check
    mov r15d, 1
    inc r11
    inc ecx
    jmp .number_digits
.number_decimal_check:
    cmp bl, '_'
    jne .number_decimal_point
    test r15d, r15d
    jz .invalid_number
    xor r15d, r15d
    inc r11
    inc ecx
    jmp .number_digits
.number_decimal_point:
    test r15d, r15d
    jz .invalid_number
    cmp bl, '.'
    jne .number_exponent_check
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .number_exponent_check
    cmp byte [r10 + rsi], '.'
    je .number_exponent_check
    cmp byte [r10 + rsi], '0'
    jb .number_exponent_check
    cmp byte [r10 + rsi], '9'
    ja .number_exponent_check
    inc r11
    inc ecx
    mov r14d, 1
    mov r15d, 1
.number_fraction_loop:
    cmp r11, r13
    jae .number_exponent_check
    movzx ebx, byte [r10 + r11]
    cmp bl, '0'
    jb .number_fraction_separator
    cmp bl, '9'
    ja .number_fraction_separator
    mov r15d, 1
    inc r11
    inc ecx
    jmp .number_fraction_loop
.number_fraction_separator:
    cmp bl, '_'
    jne .number_exponent_check
    test r15d, r15d
    jz .invalid_number
    xor r15d, r15d
    inc r11
    inc ecx
    jmp .number_fraction_loop
.number_exponent_check:
    test r15d, r15d
    jz .invalid_number
    cmp r11, r13
    jae .number_done
    movzx ebx, byte [r10 + r11]
    cmp bl, 'e'
    je .number_exponent_start
    cmp bl, 'E'
    jne .number_suffix
.number_exponent_start:
    mov r14d, 1
    inc r11
    inc ecx
    cmp r11, r13
    jae .invalid_number
    movzx ebx, byte [r10 + r11]
    cmp bl, '+'
    je .number_exponent_sign
    cmp bl, '-'
    jne .number_exponent_digits
.number_exponent_sign:
    inc r11
    inc ecx
.number_exponent_digits:
    cmp r11, r13
    jae .invalid_number
    movzx ebx, byte [r10 + r11]
    cmp bl, '0'
    jb .invalid_number
    cmp bl, '9'
    ja .invalid_number
    mov r15d, 1
.number_exponent_loop:
    cmp r11, r13
    jae .number_done
    movzx ebx, byte [r10 + r11]
    cmp bl, '0'
    jb .number_exponent_separator
    cmp bl, '9'
    ja .number_exponent_separator
    mov r15d, 1
    inc r11
    inc ecx
    jmp .number_exponent_loop
.number_exponent_separator:
    cmp bl, '_'
    jne .number_suffix
    test r15d, r15d
    jz .invalid_number
    xor r15d, r15d
    inc r11
    inc ecx
    jmp .number_exponent_loop
.number_suffix:
    test r15d, r15d
    jz .invalid_number
    cmp r11, r13
    jae .number_done
    movzx ebx, byte [r10 + r11]
    cmp bl, 'A'
    jb .number_suffix_lower
    cmp bl, 'Z'
    jbe .number_suffix_begin
.number_suffix_lower:
    cmp bl, 'a'
    jb .number_suffix_digit
    cmp bl, 'z'
    jbe .number_suffix_begin
.number_suffix_digit:
    cmp bl, '0'
    jb .number_suffix_underscore
    cmp bl, '9'
    jbe .number_suffix_begin
.number_suffix_underscore:
    cmp bl, '_'
    jne .number_done
.number_suffix_begin:
    mov rsi, r11
.number_suffix_scan:
    cmp r11, r13
    jae .number_suffix_check
    movzx ebx, byte [r10 + r11]
    cmp bl, 'A'
    jb .number_suffix_scan_lower
    cmp bl, 'Z'
    jbe .number_suffix_advance
.number_suffix_scan_lower:
    cmp bl, 'a'
    jb .number_suffix_scan_digit
    cmp bl, 'z'
    jbe .number_suffix_advance
.number_suffix_scan_digit:
    cmp bl, '0'
    jb .number_suffix_scan_underscore
    cmp bl, '9'
    jbe .number_suffix_advance
.number_suffix_scan_underscore:
    cmp bl, '_'
    jne .number_suffix_check
.number_suffix_advance:
    inc r11
    inc ecx
    jmp .number_suffix_scan
.number_suffix_check:
    mov rdi, r11
    sub rdi, rsi
    cmp rdi, 2
    je .number_suffix_len2
    cmp rdi, 3
    je .number_suffix_len3
    cmp rdi, 4
    je .number_suffix_len4
    cmp rdi, 5
    je .number_suffix_len5
    jmp .invalid_suffix
.number_suffix_len2:
    test r14d, r14d
    jnz .invalid_suffix
    cmp byte [r10 + rsi], 'i'
    jne .number_suffix_len2_u
    cmp byte [r10 + rsi + 1], '8'
    je .number_suffix_valid
.number_suffix_len2_u:
    cmp byte [r10 + rsi], 'u'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 1], '8'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_len3:
    movzx ebx, byte [r10 + rsi]
    cmp bl, 'f'
    je .number_suffix_float
    cmp bl, 'i'
    je .number_suffix_int3
    cmp bl, 'u'
    jne .invalid_suffix
.number_suffix_int3:
    test r14d, r14d
    jnz .invalid_suffix
    cmp byte [r10 + rsi + 1], '1'
    je .number_suffix_16_128
    cmp byte [r10 + rsi + 1], '3'
    je .number_suffix_32_64
    cmp byte [r10 + rsi + 1], '6'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 2], '4'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_16_128:
    cmp byte [r10 + rsi + 2], '6'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_32_64:
    cmp byte [r10 + rsi + 2], '2'
    je .number_suffix_valid
    cmp byte [r10 + rsi + 2], '4'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_float:
    test r14d, r14d
    jz .invalid_suffix
    cmp byte [r10 + rsi + 1], '3'
    je .number_suffix_float_32
    cmp byte [r10 + rsi + 1], '6'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 2], '4'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_float_32:
    cmp byte [r10 + rsi + 2], '2'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_len4:
    test r14d, r14d
    jnz .invalid_suffix
    cmp byte [r10 + rsi], 'i'
    je .number_suffix_128
    cmp byte [r10 + rsi], 'u'
    jne .invalid_suffix
.number_suffix_128:
    cmp byte [r10 + rsi + 1], '1'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 2], '2'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 3], '8'
    jne .invalid_suffix
    jmp .number_suffix_valid
.number_suffix_len5:
    test r14d, r14d
    jnz .invalid_suffix
    cmp byte [r10 + rsi], 'i'
    je .number_suffix_size
    cmp byte [r10 + rsi], 'u'
    jne .invalid_suffix
.number_suffix_size:
    cmp byte [r10 + rsi + 1], 's'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 2], 'i'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 3], 'z'
    jne .invalid_suffix
    cmp byte [r10 + rsi + 4], 'e'
    jne .invalid_suffix
.number_suffix_valid:
.number_done:
    test r15d, r15d
    jz .invalid_number
    mov dword [r9 + TOKEN_KIND], TOKEN_NUMBER
    jmp .emit_span
.invalid_base_digit:
    inc r11
    inc ecx
    jmp .invalid_number
.invalid_suffix:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_SUFFIX
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], rsi
    mov [r9 + TOKEN_LINE], edx
    mov eax, ecx
    sub eax, edi
    mov [r9 + TOKEN_COLUMN], eax
    mov rax, r11
    sub rax, rsi
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error
.invalid_number:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_NUMBER
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
.recover_numeric_tail:
    cmp r11, r13
    jae .invalid_number_done
    movzx ebx, byte [r10 + r11]
    cmp bl, 'A'
    jb .recover_numeric_lower
    cmp bl, 'Z'
    jbe .recover_numeric_advance
.recover_numeric_lower:
    cmp bl, 'a'
    jb .recover_numeric_digit
    cmp bl, 'z'
    jbe .recover_numeric_advance
.recover_numeric_digit:
    cmp bl, '0'
    jb .recover_numeric_underscore
    cmp bl, '9'
    jbe .recover_numeric_advance
.recover_numeric_underscore:
    cmp bl, '_'
    jne .invalid_number_done
.recover_numeric_advance:
    inc r11
    inc ecx
    jmp .recover_numeric_tail
.invalid_number_done:
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.string_start:
    mov dword [r9 + TOKEN_KIND], TOKEN_STRING
    cmp byte [r10 + r11], '"'
    jne .string_open
    inc r11
    inc ecx
.string_open:
    mov r15d, 0
    test dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_BYTE
    setnz r15b
.string_loop:
    cmp r11, r13
    jae .unterminated_string
    movzx ebx, byte [r10 + r11]
    cmp bl, '"'
    je .string_end
    cmp bl, 10
    je .unterminated_string
    cmp bl, 13
    je .unterminated_string
    cmp dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_RAW
    je .string_raw_content
    cmp bl, 92
    je .string_escape
    test dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_FORMATTED
    jnz .string_format_brace
    jmp .string_content
.string_format_brace:
    cmp bl, '{'
    je .string_format_open
    cmp bl, '}'
    je .string_format_close
    jmp .string_content
.string_format_open:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .invalid_format
    cmp byte [r10 + rsi], '{'
    je .string_format_escaped_open
    call .scan_interpolation
    test eax, eax
    jz .unterminated_interpolation
    jmp .string_loop
.string_format_escaped_open:
    add r11, 2
    add ecx, 2
    jmp .string_loop
.string_format_close:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .invalid_format
    cmp byte [r10 + rsi], '}'
    jne .invalid_format
    add r11, 2
    add ecx, 2
    jmp .string_loop
.string_escape:
    call .validate_escape
    test eax, eax
    jz .invalid_escape
    add r11, rax
    add ecx, eax
    jmp .string_loop
.string_content:
    cmp bl, 128
    jb .string_content_ascii
    test r15d, r15d
    jnz .invalid_literal_byte
    mov rsi, r11
    call .validate_utf8
    test eax, eax
    jz .invalid_utf8
    add r11, rax
    add ecx, eax
    jmp .string_loop
.string_content_ascii:
    cmp bl, 9
    je .string_content_tab
    inc r11
    inc ecx
    jmp .string_loop
.string_content_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .string_loop
.string_raw_content:
    cmp bl, 128
    jb .string_raw_ascii
    test r15d, r15d
    jnz .invalid_literal_byte
    mov rsi, r11
    call .validate_utf8
    test eax, eax
    jz .invalid_utf8
    add r11, rax
    add ecx, eax
    jmp .string_loop
.string_raw_ascii:
    cmp bl, 9
    je .string_raw_tab
    inc r11
    inc ecx
    jmp .string_loop
.string_raw_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .string_loop
.string_end:
    inc r11
    inc ecx
    jmp .emit_span

.character_start:
    mov dword [r9 + TOKEN_KIND], TOKEN_CHARACTER
    cmp byte [r10 + r11], 39
    jne .character_open
    inc r11
    inc ecx
.character_open:
    cmp r11, r13
    jae .unterminated_character
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .unterminated_character
    cmp bl, 13
    je .unterminated_character
    cmp bl, 39
    je .invalid_character
    mov r15d, 0
    test dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_BYTE
    setnz r15b
    cmp bl, 92
    jne .character_plain
    call .validate_escape
    test eax, eax
    jz .invalid_escape
    add r11, rax
    add ecx, eax
    jmp .character_after_value
.character_plain:
    cmp bl, 32
    jb .invalid_character
    cmp bl, 127
    jb .character_ascii
    je .invalid_character
    test r15d, r15d
    jnz .invalid_literal_byte
    mov rsi, r11
    call .validate_utf8
    test eax, eax
    jz .invalid_utf8
    add r11, rax
    add ecx, eax
    jmp .character_after_value
.character_ascii:
    test r15d, r15d
    jnz .character_ascii_byte
    inc r11
    inc ecx
    jmp .character_after_value
.character_ascii_byte:
    inc r11
    inc ecx
.character_after_value:
    cmp r11, r13
    jae .unterminated_character
    cmp byte [r10 + r11], 10
    je .unterminated_character
    cmp byte [r10 + r11], 13
    je .unterminated_character
    cmp byte [r10 + r11], 39
    jne .invalid_character
    inc r11
    inc ecx
    jmp .emit_span

.symbol_start:
    cmp bl, 127
    jae .invalid_byte
    mov dword [r9 + TOKEN_KIND], TOKEN_SYMBOL
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .symbol_one_check
    movzx edi, byte [r10 + rsi]
    cmp bl, '.'
    je .symbol_dot
    cmp bl, '?'
    je .symbol_question
    cmp bl, ':'
    je .symbol_colon
    cmp bl, '-'
    je .symbol_minus
    cmp bl, '='
    je .symbol_equal
    cmp bl, '!'
    je .symbol_bang
    cmp bl, '<'
    je .symbol_less
    cmp bl, '>'
    je .symbol_greater
    cmp bl, '&'
    je .symbol_amp
    cmp bl, '|'
    je .symbol_pipe
    cmp bl, '+'
    je .symbol_assign
    cmp bl, '*'
    je .symbol_assign
    cmp bl, '/'
    je .symbol_assign
    cmp bl, '%'
    je .symbol_assign
    cmp bl, '^'
    je .symbol_assign
    jmp .symbol_one_check
.symbol_dot:
    cmp dil, '.'
    jne .symbol_one_check
    lea rsi, [r11 + 2]
    cmp rsi, r13
    jae .symbol_two
    cmp byte [r10 + rsi], '='
    je .symbol_three
    jmp .symbol_two
.symbol_question:
    cmp dil, '?'
    je .symbol_two
    cmp dil, '.'
    je .symbol_two
    jmp .symbol_one_check
.symbol_colon:
    cmp dil, ':'
    je .symbol_two
    jmp .symbol_one_check
.symbol_minus:
    cmp dil, '>'
    je .symbol_two
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one_check
.symbol_equal:
    cmp dil, '='
    je .symbol_two
    cmp dil, '>'
    je .symbol_two
    jmp .symbol_one_check
.symbol_bang:
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one_check
.symbol_less:
    cmp dil, '='
    je .symbol_two
    cmp dil, '<'
    je .symbol_two
    jmp .symbol_one_check
.symbol_greater:
    cmp dil, '='
    je .symbol_two
    cmp dil, '>'
    je .symbol_two
    jmp .symbol_one_check
.symbol_amp:
    cmp dil, '&'
    je .symbol_two
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one_check
.symbol_pipe:
    cmp dil, '|'
    je .symbol_two
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one_check
.symbol_assign:
    cmp dil, '='
    je .symbol_two
.symbol_one_check:
    cmp bl, '@'
    je .symbol_one
    cmp bl, '('
    je .symbol_one
    cmp bl, ')'
    je .symbol_one
    cmp bl, '{'
    je .symbol_one
    cmp bl, '}'
    je .symbol_one
    cmp bl, '['
    je .symbol_one
    cmp bl, ']'
    je .symbol_one
    cmp bl, ','
    je .symbol_one
    cmp bl, ';'
    je .symbol_one
    cmp bl, '.'
    je .symbol_one
    cmp bl, '?'
    je .symbol_one
    cmp bl, ':'
    je .symbol_one
    cmp bl, '='
    je .symbol_one
    cmp bl, '<'
    je .symbol_one
    cmp bl, '>'
    je .symbol_one
    cmp bl, '|'
    je .symbol_one
    cmp bl, '^'
    je .symbol_one
    cmp bl, '&'
    je .symbol_one
    cmp bl, '+'
    je .symbol_one
    cmp bl, '-'
    je .symbol_one
    cmp bl, '*'
    je .symbol_one
    cmp bl, '/'
    je .symbol_one
    cmp bl, '%'
    je .symbol_one
    cmp bl, '!'
    je .symbol_one
    cmp bl, '~'
    je .symbol_one
    jmp .invalid_operator
.symbol_three:
    add r11, 3
    add ecx, 3
    jmp .emit_span
.symbol_two:
    add r11, 2
    add ecx, 2
    jmp .emit_span
.symbol_one:
    inc r11
    inc ecx
    jmp .emit_span

.emit_span:
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    jmp .save_token

.emit_eof:
    mov dword [r9 + TOKEN_KIND], TOKEN_EOF
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 0
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov [r8 + LEXER_OFFSET], r11
    mov [r8 + LEXER_LINE], edx
    mov [r8 + LEXER_COLUMN], ecx
    mov eax, LEXER_EOF
    jmp .return

.unterminated_string:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_UNTERMINATED_STRING
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r12
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.unterminated_comment:
    mov [r9 + TOKEN_LINE], r14d
    mov [r9 + TOKEN_COLUMN], r15d
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_UNTERMINATED_COMMENT
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r12
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.invalid_byte:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_BYTE
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov qword [r9 + TOKEN_LENGTH], 1
    mov eax, LEXER_STATUS_ERROR
    inc r11
    inc ecx

.save_error:
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r8 + LEXER_OFFSET], r11
    mov [r8 + LEXER_LINE], edx
    mov [r8 + LEXER_COLUMN], ecx
    jmp .return

.save_token:
    mov [r8 + LEXER_OFFSET], r11
    mov [r8 + LEXER_LINE], edx
    mov [r8 + LEXER_COLUMN], ecx
    xor eax, eax

.return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.invalid_escape:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_ESCAPE
    xor r14d, r14d
    jmp .recover_literal_error

.invalid_utf8:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_UTF8
    xor r14d, r14d
    jmp .recover_literal_error

.invalid_literal_byte:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_BYTE
    xor r14d, r14d
    jmp .recover_literal_error

.invalid_character:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_CHARACTER
    mov r14d, 1
    jmp .recover_literal_error

.recover_literal_error:
    mov rsi, r11
    mov edi, '"'
    cmp dword [r9 + TOKEN_KIND], TOKEN_CHARACTER
    jne .recover_literal_start
    mov edi, 39
.recover_literal_start:
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r11
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
.recover_literal_loop:
    cmp r11, r13
    jae .recover_literal_done
    movzx eax, byte [r10 + r11]
    cmp al, dil
    je .recover_literal_close
    cmp al, 10
    je .recover_literal_done
    cmp al, 13
    je .recover_literal_done
    cmp al, 9
    je .recover_literal_tab
    cmp dword [r9 + TOKEN_FLAGS], TOKEN_FLAG_RAW
    je .recover_literal_plain_advance
    cmp al, 92
    je .recover_literal_escape
.recover_literal_plain_advance:
    inc r11
    inc ecx
    jmp .recover_literal_loop
.recover_literal_escape:
    inc r11
    inc ecx
    cmp r11, r13
    jae .recover_literal_done
    movzx eax, byte [r10 + r11]
    cmp al, 10
    je .recover_literal_done
    cmp al, 13
    je .recover_literal_done
    cmp al, 9
    je .recover_literal_escape_tab
    inc r11
    inc ecx
    jmp .recover_literal_loop
.recover_literal_escape_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .recover_literal_loop
.recover_literal_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .recover_literal_loop
.recover_literal_close:
    inc r11
    inc ecx
    xor r14d, r14d
.recover_literal_done:
    test r14d, r14d
    jz .recover_literal_error_done
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_UNTERMINATED_CHARACTER
.recover_literal_error_done:
    mov rax, r11
    sub rax, rsi
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.unterminated_character:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_UNTERMINATED_CHARACTER
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r12
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.invalid_format:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_FORMAT_STRING
    xor r14d, r14d
    jmp .recover_literal_error

.unterminated_interpolation:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_UNTERMINATED_INTERPOLATION
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r12
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.invalid_operator:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_OPERATOR
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 1
    inc r11
    inc ecx
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.is_identifier_continue:
    cmp al, 'A'
    jb .identifier_continue_lower
    cmp al, 'Z'
    jbe .identifier_continue_yes
.identifier_continue_lower:
    cmp al, 'a'
    jb .identifier_continue_digit
    cmp al, 'z'
    jbe .identifier_continue_yes
.identifier_continue_digit:
    cmp al, '0'
    jb .identifier_continue_underscore
    cmp al, '9'
    jbe .identifier_continue_yes
.identifier_continue_underscore:
    cmp al, '_'
    je .identifier_continue_yes
    xor eax, eax
    ret
.identifier_continue_yes:
    mov eax, 1
    ret

.validate_escape:
    sub rsp, 8
    mov rsi, r11
    inc rsi
    cmp rsi, r13
    jae .escape_invalid
    movzx ebx, byte [r10 + rsi]
    cmp bl, 'n'
    je .escape_simple
    cmp bl, 'r'
    je .escape_simple
    cmp bl, 't'
    je .escape_simple
    cmp bl, '0'
    je .escape_simple
    cmp bl, 92
    je .escape_simple
    cmp bl, '"'
    je .escape_simple
    cmp bl, 39
    je .escape_simple
    cmp bl, 'x'
    je .escape_hex
    cmp bl, 'u'
    je .escape_unicode
    jmp .escape_invalid
.escape_simple:
    mov eax, 2
    add rsp, 8
    ret
.escape_hex:
    lea rsi, [r11 + 2]
    lea rdi, [r11 + 4]
    cmp rdi, r13
    ja .escape_invalid
    movzx ebx, byte [r10 + rsi]
    call .hex_value
    test eax, eax
    js .escape_invalid
    inc rsi
    movzx ebx, byte [r10 + rsi]
    call .hex_value
    test eax, eax
    js .escape_invalid
    mov eax, 4
    add rsp, 8
    ret
.escape_unicode:
    test r15d, r15d
    jnz .escape_invalid
    lea rsi, [r11 + 2]
    cmp rsi, r13
    jae .escape_invalid
    cmp byte [r10 + rsi], '{'
    jne .escape_invalid
    inc rsi
    xor edi, edi
    xor r14d, r14d
.escape_unicode_loop:
    cmp rsi, r13
    jae .escape_invalid
    movzx eax, byte [r10 + rsi]
    cmp al, '}'
    je .escape_unicode_end
    cmp r14d, 6
    jae .escape_invalid
    movzx ebx, byte [r10 + rsi]
    call .hex_value
    test eax, eax
    js .escape_invalid
    shl edi, 4
    or edi, eax
    inc r14d
    inc rsi
    jmp .escape_unicode_loop
.escape_unicode_end:
    test r14d, r14d
    jz .escape_invalid
    cmp edi, 0x10ffff
    ja .escape_invalid
    cmp edi, 0xd800
    jb .escape_unicode_valid
    cmp edi, 0xdfff
    jbe .escape_invalid
.escape_unicode_valid:
    mov rax, rsi
    sub rax, r11
    inc rax
    mov eax, eax
    add rsp, 8
    ret
.escape_invalid:
    xor eax, eax
    add rsp, 8
    ret

.hex_value:
    cmp bl, '0'
    jb .hex_alpha
    cmp bl, '9'
    ja .hex_alpha
    movzx eax, bl
    sub eax, '0'
    ret
.hex_alpha:
    cmp bl, 'A'
    jb .hex_lower
    cmp bl, 'F'
    ja .hex_lower
    movzx eax, bl
    sub eax, 'A' - 10
    ret
.hex_lower:
    cmp bl, 'a'
    jb .hex_invalid
    cmp bl, 'f'
    ja .hex_invalid
    movzx eax, bl
    sub eax, 'a' - 10
    ret
.hex_invalid:
    mov eax, -1
    ret

.validate_utf8:
    movzx eax, byte [r10 + rsi]
    cmp al, 0xc2
    jb .utf8_invalid
    cmp al, 0xdf
    jbe .utf8_two
    cmp al, 0xef
    jbe .utf8_three
    cmp al, 0xf4
    jbe .utf8_four
    jmp .utf8_invalid
.utf8_two:
    lea rdi, [rsi + 2]
    cmp rdi, r13
    ja .utf8_invalid
    movzx ebx, byte [r10 + rsi + 1]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    mov eax, 2
    ret
.utf8_three:
    lea rdi, [rsi + 3]
    cmp rdi, r13
    ja .utf8_invalid
    movzx ebx, byte [r10 + rsi + 1]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    cmp byte [r10 + rsi], 0xe0
    jne .utf8_three_surrogate
    cmp bl, 0xa0
    jb .utf8_invalid
.utf8_three_surrogate:
    cmp byte [r10 + rsi], 0xed
    jne .utf8_three_last
    cmp bl, 0x9f
    ja .utf8_invalid
.utf8_three_last:
    movzx ebx, byte [r10 + rsi + 2]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    mov eax, 3
    ret
.utf8_four:
    lea rdi, [rsi + 4]
    cmp rdi, r13
    ja .utf8_invalid
    movzx ebx, byte [r10 + rsi + 1]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    cmp byte [r10 + rsi], 0xf0
    jne .utf8_four_upper
    cmp bl, 0x90
    jb .utf8_invalid
.utf8_four_upper:
    cmp byte [r10 + rsi], 0xf4
    jne .utf8_four_last
    cmp bl, 0x8f
    ja .utf8_invalid
.utf8_four_last:
    movzx ebx, byte [r10 + rsi + 2]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    movzx ebx, byte [r10 + rsi + 3]
    cmp bl, 0x80
    jb .utf8_invalid
    cmp bl, 0xbf
    ja .utf8_invalid
    mov eax, 4
    ret
.utf8_invalid:
    xor eax, eax
    ret

.scan_interpolation:
    push r15
    mov esi, 1
    inc r11
    inc ecx
.interpolation_loop:
    cmp r11, r13
    jae .interpolation_invalid
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .interpolation_invalid
    cmp bl, 13
    je .interpolation_invalid
    cmp bl, '"'
    je .interpolation_quote
    cmp bl, 39
    je .interpolation_quote
    cmp bl, '/'
    je .interpolation_slash
    cmp bl, '{'
    je .interpolation_open_brace
    cmp bl, '}'
    je .interpolation_close_brace
    cmp bl, 9
    je .interpolation_tab
    inc r11
    inc ecx
    jmp .interpolation_loop
.interpolation_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .interpolation_loop
.interpolation_quote:
    mov edi, ebx
    xor r15d, r15d
    cmp dil, '"'
    jne .interpolation_quote_scan
    cmp r11, 0
    je .interpolation_quote_scan
    mov al, [r10 + r11 - 1]
    cmp al, 'r'
    jne .interpolation_quote_scan
    cmp r11, 1
    je .interpolation_quote_set_raw
    mov al, [r10 + r11 - 2]
    call .is_identifier_continue
    test eax, eax
    jnz .interpolation_quote_scan
.interpolation_quote_set_raw:
    mov r15d, 1
.interpolation_quote_scan:
    inc r11
    inc ecx
.interpolation_quote_loop:
    cmp r11, r13
    jae .interpolation_invalid
    movzx ebx, byte [r10 + r11]
    cmp bl, dil
    je .interpolation_quote_end
    cmp bl, 10
    je .interpolation_invalid
    cmp bl, 13
    je .interpolation_invalid
    cmp bl, 92
    jne .interpolation_quote_advance
    cmp r15d, 1
    je .interpolation_quote_advance
    inc r11
    inc ecx
    cmp r11, r13
    jae .interpolation_invalid
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .interpolation_invalid
    cmp bl, 13
    je .interpolation_invalid
    inc r11
    inc ecx
    jmp .interpolation_quote_loop
.interpolation_quote_advance:
    cmp bl, 9
    je .interpolation_quote_tab
    inc r11
    inc ecx
    jmp .interpolation_quote_loop
.interpolation_quote_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .interpolation_quote_loop
.interpolation_quote_end:
    inc r11
    inc ecx
    jmp .interpolation_loop
.interpolation_slash:
    lea rdi, [r11 + 1]
    cmp rdi, r13
    jae .interpolation_advance
    cmp byte [r10 + rdi], '/'
    je .interpolation_line_comment
    cmp byte [r10 + rdi], '*'
    je .interpolation_block_comment
.interpolation_advance:
    inc r11
    inc ecx
    jmp .interpolation_loop
.interpolation_line_comment:
    add r11, 2
    add ecx, 2
.interpolation_line_comment_loop:
    cmp r11, r13
    jae .interpolation_invalid
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .interpolation_invalid
    cmp bl, 13
    je .interpolation_invalid
    cmp bl, 9
    je .interpolation_line_comment_tab
    inc r11
    inc ecx
    jmp .interpolation_line_comment_loop
.interpolation_line_comment_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .interpolation_line_comment_loop
.interpolation_block_comment:
    mov r14d, 1
    add r11, 2
    add ecx, 2
.interpolation_block_loop:
    cmp r11, r13
    jae .interpolation_invalid
    movzx ebx, byte [r10 + r11]
    cmp bl, 10
    je .interpolation_invalid
    cmp bl, 13
    je .interpolation_invalid
    cmp bl, '/'
    je .interpolation_block_open
    cmp bl, '*'
    je .interpolation_block_close
    jmp .interpolation_block_advance
.interpolation_block_open:
    lea rdi, [r11 + 1]
    cmp rdi, r13
    jae .interpolation_block_advance
    cmp byte [r10 + rdi], '*'
    jne .interpolation_block_advance
    inc r14d
    add r11, 2
    add ecx, 2
    jmp .interpolation_block_loop
.interpolation_block_close:
    lea rdi, [r11 + 1]
    cmp rdi, r13
    jae .interpolation_block_advance
    cmp byte [r10 + rdi], '/'
    jne .interpolation_block_advance
    dec r14d
    add r11, 2
    add ecx, 2
    test r14d, r14d
    jnz .interpolation_block_loop
    jmp .interpolation_loop
.interpolation_block_advance:
    cmp bl, 9
    je .interpolation_block_tab
    inc r11
    inc ecx
    jmp .interpolation_block_loop
.interpolation_block_tab:
    inc r11
    mov eax, ecx
    dec eax
    and eax, 3
    add ecx, 4
    sub ecx, eax
    jmp .interpolation_block_loop
.interpolation_open_brace:
    inc esi
    inc r11
    inc ecx
    jmp .interpolation_loop
.interpolation_close_brace:
    dec esi
    inc r11
    inc ecx
    test esi, esi
    jnz .interpolation_loop
    mov eax, 1
    pop r15
    ret
.interpolation_invalid:
    xor eax, eax
    pop r15
    ret

.invalid_source_state:
    mov dword [r8 + LEXER_ERROR_CODE], LEXER_ERROR_INVALID_SOURCE
    mov eax, LEXER_STATUS_ERROR
    jmp .return

.next_invalid:
    mov eax, LEXER_STATUS_ERROR
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
