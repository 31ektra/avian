bits 64
default rel

%include "lexer.inc"

global lexer__init
global lexer__next

section .text

lexer__init:
    test rdi, rdi
    jz .init_invalid
    test rsi, rsi
    jnz .init_valid
    test rdx, rdx
    jnz .init_source_invalid
.init_valid:
    mov rax, rsi
    add rax, rdx
    jc .init_source_invalid
    mov [rdi + LEXER_SOURCE], rsi
    mov [rdi + LEXER_LENGTH], rdx
    mov qword [rdi + LEXER_OFFSET], 0
    mov dword [rdi + LEXER_LINE], 1
    mov dword [rdi + LEXER_COLUMN], 1
    mov dword [rdi + LEXER_ERROR_OFFSET], 0
    xor eax, eax
    ret
.init_source_invalid:
    mov dword [rdi + LEXER_ERROR_OFFSET], LEXER_ERROR_INVALID_SOURCE
.init_invalid:
    mov eax, LEXER_STATUS_ERROR
    ret

lexer__next:
    test rdi, rdi
    jz .next_invalid
    test rsi, rsi
    jz .next_invalid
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
    mov rax, r10
    add rax, r13
    jc .invalid_source_state
    cmp r11, r13
    ja .invalid_source_state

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
    je .line_comment
    cmp bl, '*'
    je .block_comment
    movzx ebx, byte [r10 + r11]
    jmp .begin_token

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
    inc r11
    inc ecx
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
    cmp bl, '*'
    jne .block_comment_advance
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .block_comment_advance
    cmp byte [r10 + rsi], '/'
    je .block_comment_end
.block_comment_advance:
    inc r11
    inc ecx
    jmp .block_comment_loop
.block_comment_carriage:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .block_comment_newline
    cmp byte [r10 + rsi], 10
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
    add r11, 2
    add ecx, 2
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
    jae .invalid_number
    jmp .number_base_digit
.number_base_alpha:
    cmp bl, 'A'
    jb .number_base_lower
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
    jz .invalid_number
    jmp .number_suffix
.number_base_done:
    test r15d, r15d
    jz .invalid_number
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
    jbe .number_suffix_advance
.number_suffix_lower:
    cmp bl, 'a'
    jb .number_suffix_digit
    cmp bl, 'z'
    jbe .number_suffix_advance
.number_suffix_digit:
    cmp bl, '0'
    jb .number_suffix_underscore
    cmp bl, '9'
    jbe .number_suffix_advance
.number_suffix_underscore:
    cmp bl, '_'
    jne .number_done
.number_suffix_advance:
    inc r11
    inc ecx
    jmp .number_suffix
.number_done:
    test r15d, r15d
    jz .invalid_number
    mov dword [r9 + TOKEN_KIND], TOKEN_NUMBER
    jmp .emit_span
.invalid_number:
    mov dword [r8 + LEXER_ERROR_OFFSET], LEXER_ERROR_INVALID_NUMBER
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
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
    je .string_raw_advance
    cmp bl, 92
    jne .string_advance
    inc r11
    inc ecx
    cmp r11, r13
    jae .unterminated_string
.string_advance:
.string_raw_advance:
    inc r11
    inc ecx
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
.character_loop:
    cmp r11, r13
    jae .unterminated_string
    movzx ebx, byte [r10 + r11]
    cmp bl, 39
    je .character_end
    cmp bl, 10
    je .unterminated_string
    cmp bl, 13
    je .unterminated_string
    cmp bl, 92
    jne .character_advance
    inc r11
    inc ecx
    cmp r11, r13
    jae .unterminated_string
.character_advance:
    inc r11
    inc ecx
    jmp .character_loop
.character_end:
    inc r11
    inc ecx
    jmp .emit_span

.symbol_start:
    cmp bl, 127
    jae .invalid_byte
    mov dword [r9 + TOKEN_KIND], TOKEN_SYMBOL
    cmp bl, '?'
    jne .symbol_three_dot_start
    lea rsi, [r11 + 2]
    cmp rsi, r13
    jae .symbol_two_check
    cmp byte [r10 + r11 + 1], '?'
    jne .symbol_two_check
    cmp byte [r10 + r11 + 2], '='
    je .symbol_three
.symbol_three_dot_start:
    lea rsi, [r11 + 2]
    cmp rsi, r13
    jae .symbol_two_check
    movzx ebx, byte [r10 + r11]
    movzx edi, byte [r10 + r11 + 1]
    cmp bl, '.'
    jne .symbol_three_shift
    cmp dil, '.'
    jne .symbol_two_check
    cmp byte [r10 + r11 + 2], '='
    je .symbol_three
    jmp .symbol_two
.symbol_three_shift:
    cmp bl, '<'
    je .symbol_three_shift_left
    cmp bl, '>'
    jne .symbol_two_check
.symbol_three_shift_right:
    cmp dil, '>'
    jne .symbol_two_check
    cmp byte [r10 + r11 + 2], '='
    je .symbol_three
    jmp .symbol_two
.symbol_three_shift_left:
    cmp dil, '<'
    jne .symbol_two_check
    cmp byte [r10 + r11 + 2], '='
    je .symbol_three
    jmp .symbol_two
.symbol_three:
    add r11, 3
    add ecx, 3
    jmp .emit_span
.symbol_two_check:
    lea rsi, [r11 + 1]
    cmp rsi, r13
    jae .symbol_one
    movzx ebx, byte [r10 + r11]
    movzx edi, byte [r10 + r11 + 1]
    cmp bl, ':'
    je .symbol_check_colon
    cmp bl, '-'
    je .symbol_check_arrow
    cmp bl, '='
    je .symbol_check_equal
    cmp bl, '!'
    je .symbol_check_equal
    cmp bl, '<'
    je .symbol_check_compare
    cmp bl, '>'
    je .symbol_check_compare
    cmp bl, '&'
    je .symbol_check_double
    cmp bl, '|'
    je .symbol_check_double
    cmp bl, '?'
    je .symbol_check_question
    cmp bl, '+'
    je .symbol_check_assign
    cmp bl, '-'
    je .symbol_check_assign
    cmp bl, '*'
    je .symbol_check_assign
    cmp bl, '/'
    je .symbol_check_assign
    cmp bl, '%'
    je .symbol_check_assign
    cmp bl, '^'
    je .symbol_check_assign
    cmp bl, '.'
    je .symbol_check_dot
    jmp .symbol_one
.symbol_check_colon:
    cmp dil, ':'
    je .symbol_two
    jmp .symbol_one
.symbol_check_arrow:
    cmp dil, '>'
    je .symbol_two
    jmp .symbol_check_assign
.symbol_check_equal:
    cmp dil, '='
    je .symbol_two
    cmp bl, '='
    je .symbol_check_arrow_equal
    jmp .symbol_one
.symbol_check_arrow_equal:
    cmp dil, '>'
    je .symbol_two
    jmp .symbol_one
.symbol_check_compare:
    cmp dil, '='
    je .symbol_two
    cmp bl, '<'
    je .symbol_check_shift
    cmp bl, '>'
    je .symbol_check_shift
    jmp .symbol_one
.symbol_check_shift:
    cmp dil, bl
    je .symbol_two
    jmp .symbol_one
.symbol_check_double:
    cmp dil, bl
    je .symbol_two
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one
.symbol_check_question:
    cmp dil, '?'
    je .symbol_two
    cmp dil, '.'
    je .symbol_two
    jmp .symbol_one
.symbol_check_assign:
    cmp dil, '='
    je .symbol_two
    jmp .symbol_one
.symbol_check_dot:
    cmp dil, '.'
    je .symbol_two
    jmp .symbol_one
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
    mov dword [r8 + LEXER_ERROR_OFFSET], LEXER_ERROR_UNTERMINATED_STRING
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
    mov dword [r8 + LEXER_ERROR_OFFSET], LEXER_ERROR_UNTERMINATED_COMMENT
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r12
    mov rax, r11
    sub rax, r12
    mov [r9 + TOKEN_LENGTH], rax
    mov eax, LEXER_STATUS_ERROR
    jmp .save_error

.invalid_byte:
    mov dword [r8 + LEXER_ERROR_OFFSET], LEXER_ERROR_INVALID_BYTE
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov [r9 + TOKEN_START], r11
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
.invalid_source_state:
    mov dword [r8 + LEXER_ERROR_OFFSET], LEXER_ERROR_INVALID_SOURCE
    mov dword [r9 + TOKEN_KIND], TOKEN_ERROR
    mov dword [r9 + TOKEN_FLAGS], 0
    mov [r9 + TOKEN_START], r11
    mov qword [r9 + TOKEN_LENGTH], 0
    mov [r9 + TOKEN_LINE], edx
    mov [r9 + TOKEN_COLUMN], ecx
    mov eax, LEXER_STATUS_ERROR
    jmp .return

.next_invalid:
    mov eax, LEXER_STATUS_ERROR
    ret
