; ============================================================================
; COMPUTERSYSTEMEN - FLAPPY BIRD (eerste project-check-up)
; 80386 / TASM IDEAL / 32-bit / PMODEW
;
; Focus: spelmechanica, arrays, procedures, pseudorandom buizen,
;        collision detection en score. Geen sprites of extra spelmodi.
;
; Gebaseerd op het oorspronkelijke groepsprototype (Project.zip).
; Bewerkingen uitgevoerd met AI-hulp; controleer en begrijp alles zelf.
; ============================================================================

IDEAL
P386
MODEL FLAT, C
ASSUME cs:_TEXT,ds:FLAT,es:FLAT,fs:FLAT,gs:FLAT

BIRD_X       EQU 15
PIPE_COUNT   EQU 2
SCREEN_W     EQU 80
SCREEN_H     EQU 25
GAP_HEIGHT   EQU 5      ; open rijen: gap+1 tot gap+5

CODESEG

start:
    sti
    cld

    ; Eenmalig een seed halen uit de BIOS-systeemklok.
    ; INT 1Ah / AH=00h geeft het aantal klokticks in CX:DX terug.
    xor ax, ax
    int 1Ah
    movzx eax, dx
    or eax, 1              ; xorshift mag niet met seed 0 starten
    mov [rng_state], eax

show_menu:
    mov ax, 0003h           ; 80x25 tekstmodus, scherm leeg
    int 10h
    mov ah, 01h            ; cursor verbergen
    mov cx, 2607h
    int 10h

    mov ah, 02h            ; cursor op rij 4, kolom 0
    mov bh, 0
    mov dh, 4
    mov dl, 0
    int 10h
    mov ah, 09h            ; $-beëindigde string tonen
    mov edx, offset menu_str
    int 21h

menu_input_loop:
    mov ah, 00h            ; blokkerend op een toets wachten
    int 16h
    cmp al, 27
    je exit_program
    cmp al, '1'
    je set_easy
    cmp al, '2'
    je set_normal
    cmp al, '3'
    je set_hard
    jmp menu_input_loop

set_easy:
    mov [speed_cx], 1
    mov [speed_dx], 3880h    ; 80 000 microseconden
    jmp init_game
set_normal:
    mov [speed_cx], 0
    mov [speed_dx], 0C350h   ; 50 000 microseconden
    jmp init_game
set_hard:
    mov [speed_cx], 0
    mov [speed_dx], 07530h   ; 30 000 microseconden

init_game:
    mov ax, 0003h           ; scherm wissen
    int 10h
    mov ah, 01h
    mov cx, 2607h
    int 10h

    ; Spelstatus resetten. De highscore wordt NIET gereset.
    mov [bird_y], 96       ; positie in achtsten van een tekstregel
    mov [bird_v], 0
    mov [score], 0
    mov [pipe_x], 79
    mov [pipe_x+4], 119    ; tweede buis 40 kolommen later

    ; Iedere nieuwe ronde andere openingen (geen hardcoded volgorde).
    call random_gap
    mov [pipe_gap], eax
    call random_gap
    mov [pipe_gap+4], eax

; Een frame = vertragen -> oude posities wissen -> input ->
;             toestand bijwerken -> botsing testen -> tekenen.
game_loop:
    mov ah, 86h            ; BIOS wachten (CX:DX microseconden)
    mov ecx, [speed_cx]
    mov edx, [speed_dx]
    int 15h

    ; Oude posities wissen, nog voor de toestand verandert.
    ; Een gedeelde procedure verwerkt beide buizen via een array.
    call draw_bird, 1
    call draw_pipes, 1

    ; Niet-blokkerende input: geen toets betekent verder spelen.
    mov ah, 01h
    int 16h
    jz physics
    mov ah, 00h            ; aanwezige toets uit buffer lezen
    int 16h
    cmp al, 27
    je exit_program
    cmp al, ' '
    jne physics
    mov [bird_v], -16      ; spatie = korte opwaartse impuls

physics:
    ; y neemt naar beneden toe. Negatieve snelheid = omhoog.
    ; y_nieuw = y_oud + v;  v_nieuw = min(v + 5, 16).
    mov eax, [bird_v]
    add [bird_y], eax
    add eax, 5
    cmp eax, 16
    jle save_velocity
    mov eax, 16
save_velocity:
    mov [bird_v], eax

    call update_pipes
    call check_collision    ; EAX = 1 bij botsing, anders EAX = 0
    test eax, eax
    jnz game_over

    ; Alleen geldige posities tekenen (geen BIOS-coordinaten buiten beeld).
    call draw_pipes, 0
    call draw_bird, 0
    call draw_score
    jmp game_loop

game_over:
    mov ah, 02h
    mov bh, 0
    mov dh, 11
    mov dl, 20
    int 10h
    mov ah, 09h
    mov edx, offset msg_dead
    int 21h

    ; Oude toetsaanslagen verwijderen, anders volgt soms
    ; onmiddellijk een onbedoelde herstart.
flush_keyboard:
    mov ah, 01h
    int 16h
    jz wait_restart
    mov ah, 00h
    int 16h
    jmp flush_keyboard

wait_restart:
    mov ah, 00h
    int 16h
    cmp al, ' '
    je init_game
    cmp al, 'm'
    je show_menu
    cmp al, 'M'
    je show_menu
    cmp al, 27
    je exit_program
    jmp wait_restart

exit_program:
    mov ax, 0003h
    int 10h
    mov ax, 4C00h
    int 21h

; ============================================================================
; PROCEDURES (WPO3: TASM IDEAL ARG / USES)
; ============================================================================

; Input: geen. Output: EAX = willekeurige gap-positie 4..15.
; Xorshift32: eenvoudige pseudorandom generator met een state in DATASEG.
; Dit is NIET cryptografisch veilig; dat hoeft voor obstakels ook niet.
PROC random_gap
    USES ebx, edx
    mov eax, [rng_state]
    mov edx, eax
    shl edx, 13
    xor eax, edx
    mov edx, eax
    shr edx, 17
    xor eax, edx
    mov edx, eax
    shl edx, 5
    xor eax, edx
    mov [rng_state], eax

    ; Rest bij deling door 12: 0..11, daarna +4 -> gaps 4..15.
    ; De opening is steeds vijf rijen hoog (gap+1 .. gap+5).
    xor edx, edx
    mov ebx, 12
    div ebx                  ; EDX = rest van EDX:EAX / 12
    mov eax, edx
    add eax, 4
    ret
ENDP random_gap

; De twee buizen delen EEN update-algoritme dankzij arrays.
; pipe_x[i] en pipe_gap[i] horen bij dezelfde buis.
PROC update_pipes
    USES ebx, esi
    xor esi, esi
@@next_pipe:
    mov eax, [pipe_x + esi*4]
    dec eax
    mov [pipe_x + esi*4], eax

    ; De vogel bevindt zich op kolom 15.
    ; Zodra een buis op 14 komt, is zij voorbij de vogel.
    cmp eax, BIRD_X-1
    jne @@check_reset
    inc [score]
    mov ebx, [score]
    cmp ebx, [high_score]
    jle @@check_reset
    mov [high_score], ebx

@@check_reset:
    cmp eax, 0
    jge @@advance
    mov [pipe_x + esi*4], SCREEN_W-1
    call random_gap
    mov [pipe_gap + esi*4], eax

@@advance:
    inc esi
    cmp esi, PIPE_COUNT
    jl @@next_pipe
    ret
ENDP update_pipes

; Output: EAX = 1 (geraakt), 0 (veilig).
PROC check_collision
    USES ebx, esi
    mov eax, [bird_y]
    cmp eax, 0
    jl @@hit
    cmp eax, 192           ; rij 24 wordt als verliesgrens gebruikt
    jge @@hit
    sar eax, 3             ; vaste-komma positie -> schermrij
    mov ebx, eax           ; EBX = rij van de vogel

    xor esi, esi
@@next_pipe:
    mov eax, [pipe_x + esi*4]
    cmp eax, BIRD_X
    jne @@advance

    ; Gat: rijen gap+1 .. gap+5. Al het andere is buis.
    mov eax, [pipe_gap + esi*4]
    cmp ebx, eax
    jle @@hit
    add eax, GAP_HEIGHT+1
    cmp ebx, eax
    jge @@hit

@@advance:
    inc esi
    cmp esi, PIPE_COUNT
    jl @@next_pipe
    xor eax, eax
    ret
@@hit:
    mov eax, 1
    ret
ENDP check_collision

; Teken of wis EEN volledige kolom van een buis.
; ARG x, gap, erase. erase=1 => spaties; erase=0 => buisblokken.
; Voor beide buizen wordt exact dezelfde procedure gebruikt.
PROC draw_column
    ARG @@x:dword, @@gap:dword, @@erase:dword
    USES ebx, ecx, edx, esi
    mov esi, [@@x]
    cmp esi, 0
    jl @@done
    cmp esi, SCREEN_W
    jge @@done
    xor ecx, ecx
@@row_loop:
    cmp [@@erase], 0
    jne @@write
    mov eax, [@@gap]
    cmp ecx, eax
    jle @@write
    add eax, GAP_HEIGHT+1
    cmp ecx, eax
    jge @@write
    jmp @@next_row          ; niets tekenen in de opening

@@write:
    ; BIOS cursor op (X=ESI, Y=ECX).
    mov edx, esi            ; DL = kolom (x past binnen een byte)
    mov dh, cl              ; DH = rij
    mov bh, 0
    mov ah, 02h
    int 10h

    mov al, 219             ; blokkarakter
    mov bl, 0Ah             ; groene voorgrond
    cmp [@@erase], 0
    je @@print_char
    mov al, ' '
    mov bl, 07h
@@print_char:
    mov ah, 09h
    push ecx
    mov cx, 1
    int 10h
    pop ecx
@@next_row:
    inc ecx
    cmp ecx, SCREEN_H
    jl @@row_loop
@@done:
    ret
ENDP draw_column


; Teken / wis alle buizen in de pipe_x- en pipe_gap-arrays.
; Dezelfde procedure wordt gebruikt voor wissen (1) en tekenen (0).
PROC draw_pipes
    ARG @@erase:dword
    USES ebx, edx, esi
    xor esi, esi
@@next_pipe:
    mov eax, [pipe_x + esi*4]
    mov ebx, [pipe_gap + esi*4]
    mov edx, [@@erase]
    call draw_column, eax, ebx, edx
    inc esi
    cmp esi, PIPE_COUNT
    jl @@next_pipe
    ret
ENDP draw_pipes

; Vogel tekenen/wissen op vaste kolom 15.
; Voor deze prototypeversie is de vogel gewoon '@'.
PROC draw_bird
    ARG @@erase:dword
    USES ebx, ecx, edx
    mov eax, [bird_y]
    sar eax, 3
    mov dh, al
    mov dl, BIRD_X
    mov bh, 0
    mov ah, 02h
    int 10h
    mov al, '@'
    mov bl, 0Eh
    cmp [@@erase], 0
    je @@print_char
    mov al, ' '
    mov bl, 07h
@@print_char:
    mov ah, 09h
    mov cx, 1
    int 10h
    ret
ENDP draw_bird

; Zet getal om naar precies 3 ASCII-cijfers in de score-string.
; Bij waarden groter dan 999 worden alleen de laatste 3 cijfers getoond.
; Input: number (waarde), dest (adres LAATSTE cijfer).
; Voorbeeld: 42 wordt '042'. De teller past binnen 3 cijfers.
PROC format_three_digits
    ARG @@number:dword, @@dest:dword
    USES ebx, ecx, edx, edi
    mov eax, [@@number]
    mov edi, [@@dest]
    mov ebx, 10
    mov ecx, 3
@@next_digit:
    xor edx, edx
    div ebx
    add dl, '0'
    mov [edi], dl
    dec edi
    loop @@next_digit
    ret
ENDP format_three_digits

PROC draw_score
    USES edx
    mov eax, [score]
    call format_three_digits, eax, offset score_str + 9
    mov eax, [high_score]
    call format_three_digits, eax, offset score_str + 21
    mov ah, 02h
    mov bh, 0
    mov dh, 0
    mov dl, 56
    int 10h
    mov ah, 09h
    mov edx, offset score_str
    int 21h
    ret
ENDP draw_score

; ============================================================================
; DATA - ook de array-indeling komt uit WPO2/3.
; ============================================================================
DATASEG
    menu_str db '          ===================================================',13,10
             db '                            FLAPPY BIRD',13,10
             db '          ===================================================',13,10,13,10
             db '                    Kies je moeilijkheidsgraad:',13,10,13,10
             db '                    [1] Easy   (Traag)',13,10
             db '                    [2] Normal (Standaard)',13,10
             db '                    [3] Hard   (Snel)',13,10,13,10
             db '                    Druk op 1, 2 of 3 om te spelen...',13,10
             db '                    Druk op ESC om af te sluiten.$'
    msg_dead db 'GAME OVER! Druk op SPATIE...',13,10
             db '                    [M] Menu   [ESC] Afsluiten$'
    score_str db 'Score: 000   High: 000$'

    speed_cx dd 0
    speed_dx dd 0C350h
    bird_y dd 96
    bird_v dd 0

    pipe_x dd 79, 119       ; 2 dwords: pipe_x[0], pipe_x[1]
    pipe_gap dd 8, 12       ; 2 dwords: pipe_gap[0], pipe_gap[1]
    rng_state dd 1
    score dd 0
    high_score dd 0

STACK 100h
END start
