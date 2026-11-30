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

VMEMADR      EQU 0A0000h
SCRWIDTH     EQU 320
SCRHEIGHT    EQU 200

BIRD_X       EQU 60
BIRD_W       EQU 12
BIRD_H       EQU 10

PIPE_COUNT   EQU 2
PIPE_W       EQU 20
GAP_HEIGHT   EQU 55

CODESEG

start:
    sti
    cld
    push ds
    pop es

    call load_bird_texture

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
    mov [speed_frames], 3
    jmp init_game
set_normal:
    mov [speed_frames], 2
    jmp init_game
set_hard:
    mov [speed_frames], 1

init_game:
    mov ax, 0013h
    int 10h

    ; Spelstatus resetten. De highscore wordt NIET gereset.
    mov [bird_y], 90        ; Y-positie in pixels (midden van 200)
    mov [bird_v], 0
    mov [score], 0
    mov [pipe_x], 319       ; Rechts op scherm van 320 pixels
    mov [pipe_x+4], 479     ; Tweede buis 160 pixels later


    ; Iedere nieuwe ronde andere openingen (geen hardcoded volgorde).
    call random_gap
    mov [pipe_gap], eax
    call random_gap
    mov [pipe_gap+4], eax

; Een frame = vertragen -> oude posities wissen -> input ->
;             toestand bijwerken -> botsing testen -> tekenen.
game_loop:
    ; 1. Wacht op VBlank
    mov ax, [speed_frames]
    call wait_VBLANK, ax

    ; Sound effect bijwerken (opwaartse pitch en automatisch stoppen)
    cmp [sound_timer], 0
    je @@no_sound
    dec [sound_timer]
    jz @@turn_off_sound
    sub [sound_freq], 500       ; toon iets hoger maken voor "bliep"-effect
    mov ax, [sound_freq]
    call play_tone, ax
    jmp @@no_sound
@@turn_off_sound:
    call stop_sound
@@no_sound:

    ; 2. EERST oude posities wissen (terwijl bird_y en pipe_x nog de OUDE waarden hebben!)
    call draw_bird, 1
    call draw_pipes, 1

    ; 3. Input lezen
    mov ah, 01h
    int 16h
    jz physics
    mov ah, 00h
    int 16h
    cmp al, 27
    je exit_program
    cmp al, ' '
    jne physics
    mov [bird_v], -6            ; sprong omhoog in pixels
    mov [sound_timer], 3        ; geluid 3 frames laten duren
    mov [sound_freq], 2600      ; starttoon (~460 Hz)
    call play_tone, 2600       ; sprong omhoog in pixels

physics:
    mov eax, [bird_v]
    add [bird_y], eax
    add eax, 1              ; zwaartekracht
    cmp eax, 6
    jle save_velocity
    mov eax, 6

save_velocity:
    mov [bird_v], eax

    call update_pipes
    call check_collision
    test eax, eax
    jnz game_over

    ; 5. Nieuwe posities tekenen
    call draw_pipes, 0
    call draw_bird, 0
    call draw_score
    jmp game_loop

game_over:
    call stop_sound
    mov ah, 02h
    mov bh, 0
    mov dh, 11
    mov dl, 5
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
call stop_sound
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

    ; Gap tussen Y=20 en Y=120 (ruimte genoeg boven en onder)
    xor edx, edx
    mov ebx, 100
    div ebx
    mov eax, edx
    add eax, 20
    ret
ENDP random_gap

; Laadt 120 bytes uit bird.bin in de buffer bird_sprite
PROC load_bird_texture
    USES eax, ebx, ecx, edx

    ; 1. Bestand openen (AH = 3Dh, AL = 0 = read-only)
    mov ah, 3Dh
    mov al, 0
    mov edx, offset bird_filename
    int 21h
    jc @@file_error

    mov bx, ax                  ; File handle bewaren in BX

    ; 2. 120 bytes inlezen in bird_sprite (AH = 3Fh)
    mov ah, 3Fh
    mov ecx, BIRD_W * BIRD_H
    mov edx, offset bird_sprite
    int 21h
    jc @@close_and_error

    ; 3. Bestand sluiten (AH = 3Eh)
    mov ah, 3Eh
    int 21h
    ret

@@close_and_error:
    mov ah, 3Eh
    int 21h
@@file_error:
    mov ax, 0003h
    int 10h
    mov ah, 09h
    mov edx, offset err_file_msg
    int 21h
    mov ax, 4C01h
    int 21h
ENDP load_bird_texture

PROC update_pipes
    USES ebx, esi
    xor esi, esi
@@next_pipe:
    mov eax, [pipe_x + esi*4]
    sub eax, 2              ; buis schuift 2 pixels per frame op
    mov [pipe_x + esi*4], eax

    ; Punt scoren zodra rechterkant buis voorbij BIRD_X gaat
    mov ebx, eax
    add ebx, PIPE_W
    cmp ebx, BIRD_X
    je @@add_score
    cmp ebx, BIRD_X - 1
    jne @@check_reset

@@add_score:
    inc [score]
    mov ebx, [score]
    cmp ebx, [high_score]
    jle @@check_reset
    mov [high_score], ebx

@@check_reset:
    cmp eax, -PIPE_W
    jge @@advance
    mov [pipe_x + esi*4], SCRWIDTH - 1
    call random_gap
    mov [pipe_gap + esi*4], eax

@@advance:
    inc esi
    cmp esi, PIPE_COUNT
    jl @@next_pipe
    ret
ENDP update_pipes

PROC draw_pipes
    ARG @@erase:dword
    USES eax, ebx, edx, esi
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

PROC check_collision
    USES ebx, esi
    mov eax, [bird_y]
    cmp eax, 0
    jl @@hit
    cmp eax, SCRHEIGHT - BIRD_H
    jge @@hit
    mov ebx, eax            ; EBX = bovenkant vogel (Y)

    xor esi, esi
@@next_pipe:
    ; X-overlap check: (pipe_x < BIRD_X + BIRD_W) en (pipe_x + PIPE_W > BIRD_X)
    mov eax, [pipe_x + esi*4]
    cmp eax, BIRD_X + BIRD_W
    jge @@advance
    add eax, PIPE_W
    cmp eax, BIRD_X
    jle @@advance

    ; Y-check: vogel moet volledig binnen [gap, gap + GAP_HEIGHT] zitten
    mov eax, [pipe_gap + esi*4]
    cmp ebx, eax
    jl @@hit
    add eax, GAP_HEIGHT
    mov edx, ebx
    add edx, BIRD_H
    cmp edx, eax
    jg @@hit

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
; Teken of wis een buis op kolom X (breedte PIPE_W) in Mode 13h
PROC draw_column
    ARG @@x:dword, @@gap:dword, @@erase:dword
    USES eax, ebx, ecx, edx, esi, edi

    mov esi, [@@x]
    xor ecx, ecx                ; ECX = Y (rij 0..199)

@@row_loop:
    cmp [@@erase], 0
    jne @@draw_row
    mov eax, [@@gap]
    cmp ecx, eax
    jl @@draw_row               ; Bovenste buisdeel
    add eax, GAP_HEIGHT
    cmp ecx, eax
    jge @@draw_row              ; Onderste buisdeel
    jmp @@next_row              ; Opening overslaan

@@draw_row:
    ; Bepaal kleur: 0 = zwart (wissen), 10 = lichtgroen (buis)
    mov bl, 10
    cmp [@@erase], 0
    je @@pixels
    mov bl, 0

@@pixels:
    ; Teken PIPE_W pixels horizontaal (met clipping links/rechts)
    xor edx, edx                ; EDX = offset binnen PIPE_W
@@px_loop:
    mov eax, esi
    add eax, edx                ; X = pipe_x + offset
    cmp eax, 0
    jl @@next_px
    cmp eax, SCRWIDTH
    jge @@next_px

    ; Adres = VMEMADR + (ECX * 320) + EAX
    mov edi, ecx
    imul edi, SCRWIDTH
    add edi, eax
    add edi, VMEMADR
    mov [edi], bl

@@next_px:
    inc edx
    cmp edx, PIPE_W
    jl @@px_loop

@@next_row:
    inc ecx
    cmp ecx, SCRHEIGHT
    jl @@row_loop
    ret
ENDP draw_column

; Teken of wis de vogel-texture op (BIRD_X, bird_y)
PROC draw_bird
    ARG @@erase:dword
    USES eax, ecx, esi, edi

    mov eax, [bird_y]
    cmp eax, 0
    jl @@done
    cmp eax, SCRHEIGHT - BIRD_H
    jge @@done

    imul eax, SCRWIDTH
    add eax, BIRD_X
    add eax, VMEMADR
    mov edi, eax

    mov esi, offset bird_sprite
    mov ecx, BIRD_H

@@row_loop:
    push ecx
    mov ecx, BIRD_W

@@col_loop:
    lodsb                       ; Laad pixelkleur uit bird_sprite
    cmp [@@erase], 0
    je @@draw_px
    mov [byte ptr edi], 0       ; Wis met zwart (0)
    jmp @@next_px

@@draw_px:
    cmp al, 0                   ; 0 = transparant
    je @@next_px
    mov [edi], al

@@next_px:
    inc edi
    loop @@col_loop

    add edi, SCRWIDTH - BIRD_W
    pop ecx
    loop @@row_loop

@@done:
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
    USES eax, ebx, edx
    mov eax, [score]
    call format_three_digits, eax, offset score_str + 9
    mov eax, [high_score]
    call format_three_digits, eax, offset score_str + 21
    mov ah, 02h
    mov bh, 0
    mov dh, 0
    mov dl, 16
    int 10h
    mov ah, 09h
    mov edx, offset score_str
    int 21h
    ret
ENDP draw_score

; Zet de PC Speaker aan op een opgegeven PIT-divisor (lagere divisor = hogere toon)
PROC play_tone
    ARG @@divisor:word
    USES eax, edx

    mov al, 0B6h                ; Timer 2 configureren (square wave)
    out 43h, al

    mov ax, [@@divisor]
    out 42h, al                 ; Lage byte van frequentie-deler
    mov al, ah
    out 42h, al                 ; Hoge byte van frequentie-deler

    in al, 61h                  ; Huidige status van poort 61h lezen
    or al, 03h                  ; Bits 0 en 1 aanzetten (speaker aan)
    out 61h, al
    ret
ENDP play_tone

; Zet de PC Speaker uit
PROC stop_sound
    USES eax
    in al, 61h
    and al, 0FCh                ; Bits 0 en 1 uitzetten (speaker uit)
    out 61h, al
    ret
ENDP stop_sound

; Wacht voor @@framecount vertical blanks (screen refreshes)
PROC wait_VBLANK
    ARG @@framecount:word
    USES eax, ecx, edx
    mov dx, 03DAh               ; VGA Input Status Register 1
    movzx ecx, [@@framecount]
    
@@VBlank_phase1:
    in al, dx
    and al, 8                   ; Bit 3 = Vertical Retrace actief
    jnz @@VBlank_phase1         ; Wacht tot huidige retrace voorbij is
@@VBlank_phase2:
    in al, dx
    and al, 8
    jz @@VBlank_phase2          ; Wacht tot nieuwe retrace start
    loop @@VBlank_phase1
    
    ret
ENDP wait_VBLANK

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
             db '        [M] Menu   [ESC] Afsluiten$'
    score_str db 'Score: 000   High: 000$'

    speed_frames dw 3
    bird_y dd 96
    bird_v dd 0

    pipe_x dd 79, 119       ; 2 dwords: pipe_x[0], pipe_x[1]
    pipe_gap dd 8, 12       ; 2 dwords: pipe_gap[0], pipe_gap[1]
    rng_state dd 1
    score dd 0
    high_score dd 0

    bird_filename db 'bird.bin', 0
    err_file_msg  db 'Fout: kan texture bestand niet openen/lezen!', 13, 10, '$'
    bird_sprite   db BIRD_W * BIRD_H dup (0)

    sound_timer dw 0
    sound_freq  dw 2600

STACK 100h
END start