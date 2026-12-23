; ============================================================================
; COMPUTERSYSTEMEN - graphical flying-bird game
; Intel 80386 / TASM IDEAL / 32-bit protected mode / PMODEW
; ============================================================================
IDEAL
P386
MODEL FLAT, C
ASSUME cs:_TEXT,ds:FLAT,es:FLAT,fs:FLAT,gs:FLAT

VMEMADR       EQU 0A0000h
SCRWIDTH      EQU 320
SCRHEIGHT     EQU 200
FRAME_BYTES   EQU SCRWIDTH*SCRHEIGHT
BG_WIDTH      EQU 640
BG_BYTES      EQU BG_WIDTH*SCRHEIGHT
BG_PAL_BYTES  EQU 16*3
HUD_H         EQU 12
BIRD_X        EQU 60
BIRD_W        EQU 12
BIRD_H        EQU 10
PIPE_COUNT    EQU 4
GAP_STEP      EQU 18           ; difference between small/medium/large
MIN_GAP_H     EQU 36
MIN_DISTANCE  EQU 100
DISTANCE_RANGE EQU 81          ; 100..180 pixels between pipe starts
PIPE_W        EQU 26           ; cap width
BODY_W        EQU 20
BODY_INSET    EQU 3
CAP_H         EQU 8
BONUS_SIZE    EQU 9
BONUS_X       EQU 8            ; relative to left edge of pipe
MAX_LIVES     EQU 3
GRACE_FRAMES  EQU 35
SLOW_FRAMES   EQU 175
FRAME_DELAY   EQU 2
BONUS_NONE    EQU 0
BONUS_LIFE    EQU 1
BONUS_SHIELD  EQU 2
BONUS_SLOW    EQU 3

; WPO5: one structure per obstacle, traversed with SIZE pipe_record.
STRUC pipe_record
    px         dd 0
    gap_y      dd 0
    gap_h      dd 0
    passed     dd 0
    failed     dd 0
    bonus      dd 0
ENDS pipe_record

CODESEG
start:
    sti
    cld
    push ds
    pop es

    call load_asset, offset bird_filename, offset bird_sprite, BIRD_W*BIRD_H
    call load_asset, offset bg_filename, offset background, BG_BYTES
    call load_asset, offset pal_filename, offset bg_palette, BG_PAL_BYTES

    ; BIOS clock supplies a different starting state for xorshift32.
    xor ax, ax
    int 1Ah
    movzx eax, dx
    movzx ecx, cx
    shl ecx, 16
    or eax, ecx
    or eax, 1
    mov [rng_state], eax

show_menu:
    call stop_sound
    call restore_keyboard
    mov ax, 0013h
    int 10h
    cld
    push ds
    pop es
    call set_background_palette
    mov [background_x], 0
    call draw_background
    call draw_body, 12, 0, 54
    call draw_cap, 9, 54
    call draw_cap, 9, 143
    call draw_body, 12, 151, 49
    call draw_body, 286, 0, 75
    call draw_cap, 283, 75
    call draw_cap, 283, 128
    call draw_body, 286, 136, 64
    call draw_rect, 41, 19, 238, 2, 10
    call draw_rect, 41, 177, 238, 2, 10
    call draw_rect, 41, 19, 2, 160, 10
    call draw_rect, 277, 19, 2, 160, 10
    call draw_rect, 43, 21, 234, 156, 0
    call draw_text, 127, 33, offset title_text, 15
    call draw_text, 112, 44, offset subtitle_text, 10
    call draw_rect, 64, 58, 192, 1, 8
    call draw_text, 110, 70, offset difficulty_text, 15
    call draw_text, 78, 87, offset easy_text, 10
    call draw_text, 138, 87, offset normal_text, 14
    call draw_text, 218, 87, offset hard_text, 4
    call draw_rect, 64, 105, 192, 1, 8
    call draw_text, 91, 117, offset start_help_text, 15
    call draw_text, 112, 130, offset menu_help_text, 10
    call draw_text, 133, 143, offset quit_help_text, 15
    call draw_text, 96, 158, offset life_help_text, 4
    call draw_text, 164, 158, offset shield_help_text, 9
    call draw_text, 124, 169, offset slow_help_text, 14
    call present_frame

menu_input:
    ; BIOS keyboard is fine in static menus, not in gameplay (WPO4).
    xor ah, ah
    int 16h
    cmp al, 27
    je exit_program
    cmp ah, 02h
    je set_easy
    cmp al, '1'
    je set_easy
    cmp ah, 03h
    je set_normal
    cmp al, '2'
    je set_normal
    cmp ah, 04h
    je set_hard
    cmp al, '3'
    jne menu_input

set_hard:
    mov [base_speed], 4
    mov [base_gap], 58
    jmp init_game
set_easy:
    mov [base_speed], 2
    mov [base_gap], 74
    jmp init_game
set_normal:
    mov [base_speed], 3
    mov [base_gap], 66

init_game:
    call stop_sound
    mov ax, 0013h
    int 10h
    cld
    push ds
    pop es
    call set_background_palette
    call install_keyboard
    test eax, eax
    jnz keyboard_error

    mov [bird_y], 95
    mov [bird_v], 0
    mov [score], 0
    mov [lives], MAX_LIVES
    mov [shield], 0
    mov [slow_timer], 0
    mov [grace_timer], 0
    mov [sound_timer], 0
    mov [background_x], 0
    mov [last_gap_center], 100
    mov [space_event], 0
    mov [menu_event], 0
    mov [frame_tick], 0
    call init_pipes

    ; The first Space starts movement; the menu never consumes a life.
    call render_frame
    call draw_rect, 81, 87, 158, 26, 0
    call draw_text, 118, 96, offset ready_text, 15
    call present_frame

ready_loop:
    cmp [menu_event], 0
    jne show_menu
    call wait_vblank, 1
    cmp [esc_event], 0
    jne exit_program
    xor eax, eax
    xchg al, [space_event]
    test al, al
    jz ready_loop
    call flap

game_loop:
    ; 1. Input / timers. Events are latched by the IRQ1 handler.
    call update_timers
    cmp [menu_event], 0
    jne show_menu
    cmp [esc_event], 0
    jne exit_program
    xor eax, eax
    xchg al, [space_event]
    test al, al
    jz no_flap
    call flap
no_flap:

    ; 2. Simulation, then collisions, bonuses and score.
    mov eax, [bird_v]
    add [bird_y], eax
    inc eax
    cmp eax, 6
    jle save_velocity
    mov eax, 6
save_velocity:
    mov [bird_v], eax

    call update_pipes
    call check_collision
    test eax, eax
    jz no_collision
    call handle_collision, eax
    cmp [lives], 0
    je game_over
    jmp after_bonus
no_collision:
    call check_powerups
after_bonus:
    call update_score

    ; 3. Background moves one pixel every two simulation frames.
    inc [frame_tick]
    test [frame_tick], 1
    jnz render_next
    inc [background_x]
    cmp [background_x], BG_WIDTH
    jb render_next
    mov [background_x], 0
render_next:
    call render_frame
    call present_frame
    jmp game_loop

game_over:
    call stop_sound
    call restore_keyboard
    cmp [menu_event], 0
    jne show_menu
    call render_frame
    call draw_rect, 49, 72, 222, 48, 0
    call draw_text, 133, 80, offset dead_text, 15
    call draw_text, 94, 94, offset restart_text, 15
    call draw_text, 133, 106, offset exit_text, 15
    call present_frame
wait_restart:
    call wait_vblank, 1
    mov ah, 01h
    int 16h
    jz wait_restart
    xor ah, ah
    int 16h
    cmp al, 27
    je exit_program
    cmp ah, 32h
    je show_menu
    cmp ah, 27h
    je show_menu
    cmp al, 'm'
    je show_menu
    cmp al, 'M'
    je show_menu
    cmp al, ' '
    je init_game
    jmp wait_restart

keyboard_error:
    call restore_keyboard
    mov ax, 0003h
    int 10h
    mov edx, offset key_error_msg
    mov ah, 09h
    int 21h
    mov ax, 4C01h
    int 21h

exit_program:
    call stop_sound
    call restore_keyboard
    mov ax, 0003h
    int 10h
    mov ax, 4C00h
    int 21h

; ============================================================================
; DOS FILE LOADING / PALETTE
; ============================================================================
; All runtime assets are raw bytes, generated beforehand on the host.
; Read in small chunks: the 128000-byte landscape is larger than 64 KiB.
PROC load_asset
    ARG @@filename:dword, @@dest:dword, @@length:dword
    USES eax, ebx, ecx, edx, esi, edi
    mov edx, [@@filename]
    mov ax, 3D00h
    int 21h
    jc @@file_error
    movzx ebx, ax
    mov esi, [@@dest]
    mov edi, [@@length]
@@read_chunk:
    mov ecx, edi
    cmp ecx, 16000
    jbe @@size_ok
    mov ecx, 16000
@@size_ok:
    mov edx, esi
    push ecx
    mov ah, 3Fh
    int 21h
    pop ecx
    jc @@close_error
    movzx eax, ax
    cmp eax, ecx              ; detect truncated files
    jne @@close_error
    add esi, eax
    sub edi, eax
    jnz @@read_chunk
    mov ah, 3Eh
    int 21h
    jc @@file_error
    ret
@@close_error:
    mov ah, 3Eh
    int 21h
@@file_error:
    mov ax, 0003h
    int 10h
    mov edx, offset err_file_msg
    mov ah, 09h
    int 21h
    mov ax, 4C01h
    int 21h
ENDP load_asset

; WPO4: program DAC entries 16..31, preserving bird/UI colors 0..15.
PROC set_background_palette
    USES eax, ecx, edx, esi
    mov dx, 03C8h
    mov al, 16
    out dx, al
    inc dx
    mov esi, offset bg_palette
    mov ecx, BG_PAL_BYTES
    rep outsb
    ret
ENDP set_background_palette

; ============================================================================
; INTERACTIVE KEYBOARD (IRQ 1, protected-mode interrupt 09h)
; ============================================================================
; The handler replaces the BIOS handler only while the game is active.
; DPMI INT 31h 0204/0205 retrieves/sets the protected-mode vector.
; PMODEW reflects IRQs to this handler. No DOS/BIOS calls inside it.
; On exit/menu, restore the original vector before BIOS keyboard is used.
PROC install_keyboard
    USES ebx, ecx, edx
    cmp [keyboard_installed], 0
    jne @@already
    mov ax, ds
    mov edx, offset irq_data_selector
    mov [edx], ax
    mov ax, 0204h
    mov bl, 09h
    int 31h
    jc @@error
    mov [old_key_sel], cx
    mov [old_key_off], edx
    mov [space_down], 0
    mov [space_event], 0
    mov [esc_event], 0
    mov [menu_event], 0
    mov [extended_key], 0
    mov ax, 0205h
    mov bl, 09h
    mov cx, cs
    mov edx, offset keyboard_irq
    int 31h
    jc @@error
    mov [keyboard_installed], 1
@@already:
    xor eax, eax
    ret
@@error:
    mov eax, 1
    ret
ENDP install_keyboard

PROC restore_keyboard
    USES eax, ebx, ecx, edx
    cmp [keyboard_installed], 0
    je @@done
    mov ax, 0205h
    mov bl, 09h
    mov cx, [old_key_sel]
    mov edx, [old_key_off]
    int 31h
    jc @@error
    mov [keyboard_installed], 0
@@done:
    ret
@@error:
    mov ax, 4C01h
    int 21h                 ; DOS extender performs termination cleanup
ENDP restore_keyboard

; DS at interrupt entry is not guaranteed. Read the stored selector via CS.
; No stack frame: IRETD returns directly to the interrupted program.
keyboard_irq:
    push eax
    push ds
    mov ax, [cs:irq_data_selector]
    mov ds, ax
    in al, 60h
    cmp al, 0E0h
    jne irq_not_prefix
    mov [extended_key], 1
    jmp SHORT irq_ack
irq_not_prefix:
    cmp [extended_key], 0
    je irq_regular
    mov [extended_key], 0
    jmp irq_ack
irq_regular:
    cmp al, 39h               ; Space make (press)
    jne irq_space_release
    cmp [space_down], 0       ; ignore keyboard auto-repeat
    jne irq_ack
    mov [space_down], 1
    mov [space_event], 1
    jmp irq_ack
irq_space_release:
    cmp al, 0B9h              ; Space break (release)
    jne irq_escape
    mov [space_down], 0
    jmp irq_ack
irq_escape:
    cmp al, 01h
    jne irq_menu
    mov [esc_event], 1
    jmp irq_ack
irq_menu:
    cmp al, 27h               ; AZERTY
    je irq_mark_menu
    cmp al, 32h               ; QWERTY
    jne irq_ack
irq_mark_menu:
    mov [menu_event], 1
irq_ack:
    mov al, 20h               ; end-of-interrupt to master PIC
    out 20h, al
    pop ds
    pop eax
    iretd
irq_data_selector dw 0

; ============================================================================
; RANDOM GENERATION / PIPE STRUCTURES
; ============================================================================
; EAX = xorshift32() mod limit. limit > 0.
PROC random_below
    ARG @@limit:dword
    USES edx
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
    xor edx, edx
    div [@@limit]
    mov eax, edx
    ret
ENDP random_below

; Set the geometry of one recycled pipe and choose its optional bonus.
; Neighboring gap centers move by at most 32px before boundary clamping.
PROC generate_pipe
    ARG @@ptr:dword, @@x:dword
    USES eax, ebx, ecx, edx, esi
    mov esi, [@@ptr]
    mov eax, [@@x]
    mov [esi + pipe_record.px], eax
    mov [esi + pipe_record.passed], 0
    mov [esi + pipe_record.failed], 0
    mov [esi + pipe_record.bonus], BONUS_NONE

    ; Randomly choose one of the OTHER two gap categories (0, 1, 2).
    ; Each new pipe therefore has a visibly different size from its predecessor.
    call random_below, 2
    inc eax
    add eax, [last_gap_kind]
    cmp eax, 3
    jb @@kind_ok
    sub eax, 3
@@kind_ok:
    mov [last_gap_kind], eax
    imul eax, GAP_STEP
    add eax, [base_gap]
    sub eax, GAP_STEP

    ; Score progression: subtract up to 8, but keep a playable minimum.
    mov ecx, [score]
    shr ecx, 2
    cmp ecx, 8
    jbe @@shrink
    mov ecx, 8
@@shrink:
    sub eax, ecx
    cmp eax, MIN_GAP_H
    jge @@gap_ok
    mov eax, MIN_GAP_H
@@gap_ok:
    mov [esi + pipe_record.gap_h], eax
    ; Center from previous pipe +/-32 pixels.
    call random_below, 65
    sub eax, 32
    add eax, [last_gap_center]
    mov ebx, [esi + pipe_record.gap_h]
    shr ebx, 1
    mov edx, HUD_H + CAP_H + 6
    add edx, ebx
    cmp eax, edx
    jge @@min_ok
    mov eax, edx
@@min_ok:
    mov edx, SCRHEIGHT - CAP_H - 6
    sub edx, [esi + pipe_record.gap_h]
    add edx, ebx
    cmp eax, edx
    jle @@max_ok
    mov eax, edx
@@max_ok:
    mov [last_gap_center], eax
    sub eax, ebx
    mov [esi + pipe_record.gap_y], eax

    ; 1/4 chance of a bonus; three equiprobable kinds.
    call random_below, 4
    test eax, eax
    jnz @@done
    call random_below, 3
    inc eax
    mov [esi + pipe_record.bonus], eax
@@done:
    ret
ENDP generate_pipe

PROC init_pipes
    USES eax, ebx, ecx, esi
    call random_below, 3
    mov [last_gap_kind], eax
    mov esi, offset pipe_list
    mov ebx, 180
    mov ecx, PIPE_COUNT
@@next:
    call generate_pipe, esi, ebx
    call random_below, DISTANCE_RANGE ; next pipe distance: 100..180
    add ebx, MIN_DISTANCE
    add ebx, eax
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    ret
ENDP init_pipes

; Move all obstacles first; then recycle hidden ones behind the rightmost.
PROC update_pipes
    USES eax, ebx, ecx, edx, esi
    mov ebx, [base_speed]
    cmp [slow_timer], 0
    je @@speed_ok
    dec [slow_timer]
    dec ebx
    cmp ebx, 1
    jge @@speed_ok
    mov ebx, 1
@@speed_ok:
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
    mov edx, -10000
@@move:
    sub [esi + pipe_record.px], ebx
    mov eax, [esi + pipe_record.px]
    cmp eax, edx
    jle @@not_rightmost
    mov edx, eax
@@not_rightmost:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@move
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@recycle:
    cmp [esi + pipe_record.px], -PIPE_W
    jg @@advance
    call random_below, DISTANCE_RANGE
    add edx, eax
    add edx, MIN_DISTANCE
    call generate_pipe, esi, edx
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@recycle
    ret
ENDP update_pipes

; Award a point once, when the whole pipe has passed the bird.
; A collided pipe is marked failed, including hits during invulnerability.
PROC update_score
    USES eax, ecx, esi
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@next:
    cmp [esi + pipe_record.passed], 0
    jne @@advance
    mov eax, [esi + pipe_record.px]
    add eax, PIPE_W
    cmp eax, BIRD_X
    jg @@advance
    mov [esi + pipe_record.passed], 1
    cmp [esi + pipe_record.failed], 0
    jne @@advance
    inc [score]
    mov eax, [score]
    cmp eax, [high_score]
    jbe @@advance
    mov [high_score], eax
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    ret
ENDP update_score

; ============================================================================
; COLLISIONS / LIVES / POWER-UPS
; ============================================================================
; Half-open rectangles [x,x+w), [y,y+h). Touching an edge alone is safe.
; Return EAX=1 on overlap between a rectangle and the bird, else 0.
PROC rect_hit
    ARG @@x:dword, @@y:dword, @@w:dword, @@h:dword
    USES ebx
    mov eax, [@@x]
    cmp eax, BIRD_X + BIRD_W
    jge @@miss
    add eax, [@@w]
    cmp eax, BIRD_X
    jle @@miss
    mov eax, [@@y]
    mov ebx, [bird_y]
    add ebx, BIRD_H
    cmp eax, ebx
    jge @@miss
    add eax, [@@h]
    cmp eax, [bird_y]
    jle @@miss
    mov eax, 1
    ret
@@miss:
    xor eax, eax
    ret
ENDP rect_hit

; Returns: EAX=0 no collision, -1 screen edge, or address of hit pipe.
; Check the same four rectangles that are drawn (body and cap separately).
PROC check_collision
    USES ebx, ecx, edx, esi, edi
    cmp [bird_y], HUD_H
    jl @@edge
    cmp [bird_y], SCRHEIGHT - BIRD_H
    jg @@edge
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@next:
    mov ebx, [esi + pipe_record.px]
    cmp ebx, BIRD_X + BIRD_W
    jge SHORT @@advance
    mov eax, ebx
    add eax, PIPE_W
    cmp eax, BIRD_X
    jle @@advance
    mov edx, [esi + pipe_record.gap_y]
    sub edx, CAP_H
    lea edi, [ebx + BODY_INSET]
    mov eax, edx
    sub eax, HUD_H
    call rect_hit, edi, HUD_H, BODY_W, eax
    test eax, eax
    jnz @@hit
    call rect_hit, ebx, edx, PIPE_W, CAP_H
    test eax, eax
    jnz @@hit
    mov edx, [esi + pipe_record.gap_y]
    add edx, [esi + pipe_record.gap_h]
    call rect_hit, ebx, edx, PIPE_W, CAP_H
    test eax, eax
    jnz @@hit
    add edx, CAP_H
    mov eax, SCRHEIGHT
    sub eax, edx
    call rect_hit, edi, edx, BODY_W, eax
    test eax, eax
    jnz @@hit
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    xor eax, eax
    ret
@@edge:
    mov eax, -1
    ret
@@hit:
    mov eax, esi
    ret
ENDP check_collision

; Respond to a hit once, then blink briefly without losing more lives.
; Recenter inside the hit pipe's opening so the bird can recover.
PROC handle_collision
    ARG @@hit_pipe:dword
    USES eax, ebx, ecx, esi
    mov esi, [@@hit_pipe]
    cmp esi, -1
    jne @@mark
    ; A screen-edge hit may occur while overlapping a pipe horizontally.
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@find:
    mov eax, [esi + pipe_record.px]
    cmp eax, BIRD_X+BIRD_W
    jge @@skip
    add eax, PIPE_W
    cmp eax, BIRD_X
    jg @@mark
@@skip:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@find
    mov [bird_y], 95
    jmp @@damage
@@mark:
    mov [esi + pipe_record.failed], 1
    ; Cancel only this pipe's uncollected bonus before recentering the bird.
    mov [esi + pipe_record.bonus], BONUS_NONE
    mov eax, [esi + pipe_record.gap_h]
    sub eax, BIRD_H
    shr eax, 1
    add eax, [esi + pipe_record.gap_y]
    mov [bird_y], eax
@@damage:
    mov [bird_v], 0
    cmp [grace_timer], 0
    jne @@done
    cmp [shield], 0
    je @@lose_life
    mov [shield], 0
    jmp @@start_grace
@@lose_life:
    dec [lives]
@@start_grace:
    mov [grace_timer], GRACE_FRAMES
    mov [sound_timer], 3
    mov [sound_divisor], 4200
    call play_tone, 4200
@@done:
    ret
ENDP handle_collision

; Bonuses travel with the pipe and occupy its gap center.
PROC check_powerups
    USES eax, ebx, ecx, edx, esi
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@next:
    cmp [esi + pipe_record.bonus], BONUS_NONE
    je @@advance
    mov ebx, [esi + pipe_record.px]
    add ebx, BONUS_X
    mov edx, [esi + pipe_record.gap_h]
    sub edx, BONUS_SIZE
    shr edx, 1
    add edx, [esi + pipe_record.gap_y]
    call rect_hit, ebx, edx, BONUS_SIZE, BONUS_SIZE
    test eax, eax
    jz @@advance
    mov eax, [esi + pipe_record.bonus]
    mov [esi + pipe_record.bonus], BONUS_NONE
    cmp eax, BONUS_LIFE
    jne @@shield
    cmp [lives], MAX_LIVES
    jae @@collect_sound
    inc [lives]
    jmp @@collect_sound
@@shield:
    cmp eax, BONUS_SHIELD
    jne @@slow
    mov [shield], 1
    jmp @@collect_sound
@@slow:
    mov [slow_timer], SLOW_FRAMES
@@collect_sound:
    mov [sound_timer], 4
    mov [sound_divisor], 1800
    call play_tone, 1800
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    ret
ENDP check_powerups

PROC flap
    mov [bird_v], -6
    mov [sound_timer], 3
    mov [sound_divisor], 2600
    call play_tone, 2600
    ret
ENDP flap

PROC update_timers
    USES eax
    cmp [grace_timer], 0
    je @@sound
    dec [grace_timer]
@@sound:
    cmp [sound_timer], 0
    je @@done
    dec [sound_timer]
    jz @@stop
    sub [sound_divisor], 250
    mov eax, [sound_divisor]
    call play_tone, eax
    jmp @@done
@@stop:
    call stop_sound
@@done:
    ret
ENDP update_timers

; ============================================================================
; RENDERING: DRAW TO RAM, COPY ONE FRAME TO VGA AT VBLANK
; ============================================================================
PROC render_frame
    call draw_background
    call draw_pipes
    call draw_powerups
    call draw_bird
    call draw_hud
    ret
ENDP render_frame

; Copy 320 visible pixels from every 640-pixel row.
; Near the right edge, split the row into two copies (wrap-around).
PROC draw_background
    USES eax, ebx, ecx, edx, esi, edi
    mov ebx, offset background
    mov edi, offset backbuffer
    mov edx, SCRHEIGHT
@@row:
    mov esi, ebx
    add esi, [background_x]
    mov eax, BG_WIDTH
    sub eax, [background_x]
    cmp eax, SCRWIDTH
    jbe @@first
    mov eax, SCRWIDTH
@@first:
    mov ecx, eax
    rep movsb
    mov ecx, SCRWIDTH
    sub ecx, eax
    mov esi, ebx
    rep movsb
    add ebx, BG_WIDTH
    dec edx
    jnz @@row
    ret
ENDP draw_background

PROC present_frame
    USES ecx, esi, edi
    call wait_vblank, FRAME_DELAY
    mov esi, offset backbuffer
    mov edi, VMEMADR
    mov ecx, FRAME_BYTES/4
    rep movsd
    ret
ENDP present_frame

; Filled rectangle with clipping on all four sides.
; Each horizontal row is written with REP STOSB, not individual multiplies.
PROC draw_rect
    ARG @@x:dword, @@y:dword, @@w:dword, @@h:dword, @@color:dword
    USES eax, ebx, ecx, edx, esi, edi
    mov eax, [@@x]
    mov ebx, eax
    add ebx, [@@w]            ; right edge (exclusive)
    cmp eax, 0
    jge @@left_ok
    xor eax, eax
@@left_ok:
    cmp ebx, SCRWIDTH
    jle @@right_ok
    mov ebx, SCRWIDTH
@@right_ok:
    sub ebx, eax              ; clipped width
    jle @@done
    mov esi, [@@y]
    mov edx, esi
    add edx, [@@h]
    cmp esi, 0
    jge @@top_ok
    xor esi, esi
@@top_ok:
    cmp edx, SCRHEIGHT
    jle @@bottom_ok
    mov edx, SCRHEIGHT
@@bottom_ok:
    sub edx, esi              ; clipped height
    jle @@done
    imul esi, SCRWIDTH
    add eax, esi
    mov edi, offset backbuffer
    add edi, eax
    mov eax, [@@color]
    mov esi, SCRWIDTH
    sub esi, ebx              ; skip remaining pixels after each row
@@row:
    mov ecx, ebx
    rep stosb
    add edi, esi
    dec edx
    jnz @@row
@@done:
    ret
ENDP draw_rect

; Same small body/cap routine draws both top and bottom segments.
; The right and left highlights are rectangles too.
PROC draw_body
    ARG @@x:dword, @@y:dword, @@h:dword
    USES eax
    mov eax, [@@x]
    call draw_rect, eax, [@@y], BODY_W, [@@h], 2
    inc eax
    call draw_rect, eax, [@@y], 3, [@@h], 10
    add eax, BODY_W - 3
    call draw_rect, eax, [@@y], 2, [@@h], 8
    ret
ENDP draw_body

PROC draw_cap
    ARG @@x:dword, @@y:dword
    USES eax, ebx
    mov eax, [@@x]
    mov ebx, [@@y]
    call draw_rect, eax, ebx, PIPE_W, CAP_H, 8
    inc eax
    inc ebx
    call draw_rect, eax, ebx, PIPE_W-2, CAP_H-2, 10
    ret
ENDP draw_cap

PROC draw_pipes
    USES eax, ebx, ecx, edx, esi, edi
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@next:
    mov ebx, [esi + pipe_record.px]
    cmp ebx, SCRWIDTH
    jge @@advance
    cmp ebx, -PIPE_W
    jle @@advance
    mov edx, [esi + pipe_record.gap_y]
    sub edx, CAP_H
    mov eax, edx
    sub eax, HUD_H
    lea edi, [ebx + BODY_INSET]
    call draw_body, edi, HUD_H, eax
    call draw_cap, ebx, edx
    mov edx, [esi + pipe_record.gap_y]
    add edx, [esi + pipe_record.gap_h]
    call draw_cap, ebx, edx
    add edx, CAP_H
    mov eax, SCRHEIGHT
    sub eax, edx
    call draw_body, edi, edx, eax
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    ret
ENDP draw_pipes

; Draw a 9x9 icon from simple rectangles with a colored symbol.
PROC draw_powerups
    USES eax, ebx, ecx, edx, esi
    mov esi, offset pipe_list
    mov ecx, PIPE_COUNT
@@next:
    mov eax, [esi + pipe_record.bonus]
    test eax, eax
    jz @@advance
    mov ebx, [esi + pipe_record.px]
    add ebx, BONUS_X
    mov edx, [esi + pipe_record.gap_h]
    sub edx, BONUS_SIZE
    shr edx, 1
    add edx, [esi + pipe_record.gap_y]
    call draw_rect, ebx, edx, BONUS_SIZE, BONUS_SIZE, 15
    inc ebx
    inc edx
    cmp eax, BONUS_LIFE
    jne @@shield
    call draw_rect, ebx, edx, 7, 7, 4
    add ebx, 2
    add edx, 2
    call draw_rect, ebx, edx, 3, 3, 15
    jmp @@advance
@@shield:
    cmp eax, BONUS_SHIELD
    jne @@slow
    call draw_rect, ebx, edx, 7, 7, 9
    add ebx, 2
    add edx, 1
    call draw_rect, ebx, edx, 3, 5, 15
    jmp @@advance
@@slow:
    call draw_rect, ebx, edx, 7, 7, 14
    add ebx, 3
    add edx, 1
    call draw_rect, ebx, edx, 1, 5, 0
@@advance:
    add esi, SIZE pipe_record
    dec ecx
    jnz @@next
    ret
ENDP draw_powerups

; Transparent sprite (index 0); protected by collision/recovery bounds.
PROC draw_bird
    USES eax, ecx, edx, esi, edi
    cmp [grace_timer], 0
    je @@draw
    test [frame_tick], 4
    jnz @@done
@@draw:
    mov eax, [bird_y]
    cmp eax, HUD_H
    jl @@done
    cmp eax, SCRHEIGHT-BIRD_H
    jg @@done
    imul eax, SCRWIDTH
    add eax, BIRD_X
    mov edi, offset backbuffer
    add edi, eax
    mov esi, offset bird_sprite
    mov edx, BIRD_H
@@row:
    mov ecx, BIRD_W
@@pixel:
    lodsb
    test al, al
    jz @@transparent
    mov [edi], al
@@transparent:
    inc edi
    dec ecx
    jnz @@pixel
    add edi, SCRWIDTH-BIRD_W
    dec edx
    jnz @@row
@@done:
    ret
ENDP draw_bird

; ============================================================================
; HUD: 5x7 pixel font, all graphics drawn in the backbuffer.
; ============================================================================
PROC format_digits
    ARG @@value:dword, @@last:dword
    USES eax, ebx, ecx, edx, edi
    mov eax, [@@value]
    mov edi, [@@last]
    mov ebx, 10
    mov ecx, 6
@@digit:
    xor edx, edx
    div ebx
    add dl, '0'
    mov [edi], dl
    dec edi
    dec ecx
    jnz @@digit
    ret
ENDP format_digits

; Text may be placed only where the complete string fits on screen.
; Glyph rows are five bits, high bit first; one blank column between letters.
PROC draw_text
    ARG @@x:dword, @@y:dword, @@str:dword, @@color:dword
    USES eax, ebx, ecx, edx, esi, edi
    mov edi, [@@y]
    imul edi, SCRWIDTH
    add edi, [@@x]
    add edi, offset backbuffer
    mov esi, [@@str]
@@character:
    movzx eax, [byte ptr esi]
    inc esi
    test eax, eax
    jz @@done
    sub eax, 32
    cmp eax, 58
    ja @@space
    imul eax, 7
    add eax, offset font_data
    mov ebx, eax
    push edi
    mov edx, 7
@@glyph_row:
    mov al, [ebx]
    inc ebx
    mov ah, 16
    mov ecx, 5
@@glyph_pixel:
    test al, ah
    jz @@empty
    push eax
    mov eax, [@@color]
    mov [edi], al
    pop eax
@@empty:
    shr ah, 1
    inc edi
    dec ecx
    jnz @@glyph_pixel
    add edi, SCRWIDTH-5
    dec edx
    jnz @@glyph_row
    pop edi
@@space:
    add edi, 6
    jmp @@character
@@done:
    ret
ENDP draw_text

PROC draw_hud
    USES eax
    call draw_rect, 0, 0, SCRWIDTH, HUD_H, 0
    mov eax, [lives]
    add al, '0'
    mov [hud_lives], al
    call format_digits, [score], offset hud_score + 5
    call format_digits, [high_score], offset hud_best + 5
    call draw_text, 3, 2, offset hud_text, 15
    cmp [shield], 0
    je @@slow
    call draw_text, 245, 2, offset shield_text, 9
@@slow:
    cmp [slow_timer], 0
    je @@done
    call draw_text, 290, 2, offset slow_text, 14
@@done:
    ret
ENDP draw_hud

; ============================================================================
; PC SPEAKER / FRAME TIMING (same basic hardware logic as previous version)
; ============================================================================
PROC play_tone
    ARG @@divisor:dword
    USES eax
    mov al, 0B6h
    out 43h, al
    mov eax, [@@divisor]
    out 42h, al
    mov al, ah
    out 42h, al
    in al, 61h
    or al, 03h
    out 61h, al
    ret
ENDP play_tone

PROC stop_sound
    USES eax
    in al, 61h
    and al, 0FCh
    out 61h, al
    ret
ENDP stop_sound

PROC wait_vblank
    ARG @@count:dword
    USES eax, ecx, edx
    mov dx, 03DAh
    mov ecx, [@@count]
    jecxz @@done
@@retrace_end:
    in al, dx
    test al, 8
    jnz @@retrace_end
@@retrace_start:
    in al, dx
    test al, 8
    jz @@retrace_start
    dec ecx
    jnz @@retrace_end
@@done:
    ret
ENDP wait_vblank

DATASEG
    title_text db 'FLAPPY BIRD',0
    subtitle_text db 'COMPUTERSYSTEMEN',0
    difficulty_text db 'CHOOSE DIFFICULTY',0
    easy_text db '1 EASY',0
    normal_text db '2 NORMAL',0
    hard_text db '3 HARD',0
    start_help_text db 'SPACE TO START AND FLAP',0
    menu_help_text db 'M: MENU IN GAME',0
    quit_help_text db 'ESC: QUIT',0
    life_help_text db 'RED LIFE',0
    shield_help_text db 'BLUE SHIELD',0
    slow_help_text db 'YELLOW SLOW',0
    err_file_msg db 'Asset missing or incomplete: BIRD.BIN, BG.BIN or BG.PAL',13,10,'$'
    key_error_msg db 'Cannot install protected-mode keyboard handler.',13,10,'$'
    bird_filename db 'BIRD.BIN',0
    bg_filename db 'BG.BIN',0
    pal_filename db 'BG.PAL',0

    ready_text db 'SPACE TO START',0
    dead_text db 'GAME OVER',0
    restart_text db 'SPACE: RESTART  M: MENU',0
    exit_text db 'ESC: QUIT',0
    shield_text db 'SHIELD',0
    slow_text db 'SLOW',0
    hud_text db 'LIVES:'
    hud_lives db '3'
    db '  SCORE:'
    hud_score db '000000'
    db '  BEST:'
    hud_best db '000000',0

    base_speed dd 3
    base_gap dd 66
    bird_y dd 95
    bird_v dd 0
    score dd 0
    high_score dd 0
    lives dd MAX_LIVES
    shield dd 0
    slow_timer dd 0
    grace_timer dd 0
    sound_timer dd 0
    sound_divisor dd 2600
    frame_tick dd 0
    background_x dd 0
    rng_state dd 1
    last_gap_center dd 100
    last_gap_kind dd 0
    pipe_list pipe_record PIPE_COUNT dup (<0,0,0,0,0,0>)

    old_key_off dd 0
    old_key_sel dw 0
    keyboard_installed db 0
    space_down db 0
    space_event db 0
    esc_event db 0
    menu_event db 0
    extended_key db 0

    ; Font data below: space through Z, indexed by ASCII-32.
    font_data db 0,0,0,0,0,0,0 ; ' '
              db 0,0,0,0,0,0,0 ; '!'
              db 0,0,0,0,0,0,0 ; '"'
              db 0,0,0,0,0,0,0 ; '#'
              db 0,0,0,0,0,0,0 ; '$'
              db 0,0,0,0,0,0,0 ; '%'
              db 0,0,0,0,0,0,0 ; '&'
              db 0,0,0,0,0,0,0 ; "'"
              db 0,0,0,0,0,0,0 ; '('
              db 0,0,0,0,0,0,0 ; ')'
              db 0,0,0,0,0,0,0 ; '*'
              db 0,0,0,0,0,0,0 ; '+'
              db 0,0,0,0,0,0,0 ; ','
              db 0,0,0,0,0,0,0 ; '-'
              db 0,0,0,0,0,0,0 ; '.'
              db 0,0,0,0,0,0,0 ; '/'
              db 14,17,19,21,25,17,14 ; '0'
              db 4,12,4,4,4,4,14 ; '1'
              db 14,17,1,2,4,8,31 ; '2'
              db 30,1,1,14,1,1,30 ; '3'
              db 2,6,10,18,31,2,2 ; '4'
              db 31,16,16,30,1,1,30 ; '5'
              db 14,16,16,30,17,17,14 ; '6'
              db 31,1,2,4,8,8,8 ; '7'
              db 14,17,17,14,17,17,14 ; '8'
              db 14,17,17,15,1,1,14 ; '9'
              db 0,4,4,0,4,4,0 ; ':'
              db 0,0,0,0,0,0,0 ; ';'
              db 0,0,0,0,0,0,0 ; '<'
              db 0,0,0,0,0,0,0 ; '='
              db 0,0,0,0,0,0,0 ; '>'
              db 0,0,0,0,0,0,0 ; '?'
              db 0,0,0,0,0,0,0 ; '@'
              db 14,17,17,31,17,17,17 ; 'A'
              db 30,17,17,30,17,17,30 ; 'B'
              db 15,16,16,16,16,16,15 ; 'C'
              db 30,17,17,17,17,17,30 ; 'D'
              db 31,16,16,30,16,16,31 ; 'E'
              db 31,16,16,30,16,16,16 ; 'F'
              db 15,16,16,23,17,17,15 ; 'G'
              db 17,17,17,31,17,17,17 ; 'H'
              db 14,4,4,4,4,4,14 ; 'I'
              db 7,2,2,2,18,18,12 ; 'J'
              db 17,18,20,24,20,18,17 ; 'K'
              db 16,16,16,16,16,16,31 ; 'L'
              db 17,27,21,21,17,17,17 ; 'M'
              db 17,25,21,19,17,17,17 ; 'N'
              db 14,17,17,17,17,17,14 ; 'O'
              db 30,17,17,30,16,16,16 ; 'P'
              db 14,17,17,17,21,18,13 ; 'Q'
              db 30,17,17,30,20,18,17 ; 'R'
              db 15,16,16,14,1,1,30 ; 'S'
              db 31,4,4,4,4,4,4 ; 'T'
              db 17,17,17,17,17,17,14 ; 'U'
              db 17,17,17,17,17,10,4 ; 'V'
              db 17,17,17,21,21,27,17 ; 'W'
              db 17,17,10,4,10,17,17 ; 'X'
              db 17,17,10,4,4,4,4 ; 'Y'
              db 31,1,2,4,8,16,31 ; 'Z'
    ; Asset buffers + off-screen frame. No large zero arrays in the EXE.
UDATASEG
    bird_sprite db BIRD_W*BIRD_H dup (?)
    bg_palette db BG_PAL_BYTES dup (?)
    background db BG_BYTES dup (?)
    backbuffer db FRAME_BYTES dup (?)

STACK 1000h
END start
