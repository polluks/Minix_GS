; Minix GS context switching: interrupt/BRK save, process restart, and the
; BRK syscall wrapper.
;
; Frame layout on the process's own (bank-0) hardware stack, low->high:
;   [zp(72)][DB(1)][DP(2)][Y(2)][X(2)][A(2)][P(1)][PC(2)][PB(1)] = 85 bytes
; The CPU pushes PB, then PC, then P (native 65816 order -- verified in
; GSSquared's brk_cop/IRQ and on real hardware), then the prolog pushes
; A/X/Y/DP/DB.  save() stores SP (= frame base) in proc_ptr->p_sp
; (offset 0), switches to the bank-0 kernel stack, and calls the C
; dispatcher; restart() undoes it and RTI's into the chosen process.
;
; All dispatchers run with I=1 between save and restart, so pick_proc() is
; only ever reached in trap/interrupt context (see AGENTS.md).

    section "text.far.context.0","acrx"
    a16
    x16

; Save/restore r0-r31 + btmp0-3 ($00-$47, DP=0).  Without this the C
; dispatchers clobber the temporaries of the interrupted code.
    macro zp_push
    pei ($00)
    pei ($02)
    pei ($04)
    pei ($06)
    pei ($08)
    pei ($0A)
    pei ($0C)
    pei ($0E)
    pei ($10)
    pei ($12)
    pei ($14)
    pei ($16)
    pei ($18)
    pei ($1A)
    pei ($1C)
    pei ($1E)
    pei ($20)
    pei ($22)
    pei ($24)
    pei ($26)
    pei ($28)
    pei ($2A)
    pei ($2C)
    pei ($2E)
    pei ($30)
    pei ($32)
    pei ($34)
    pei ($36)
    pei ($38)
    pei ($3A)
    pei ($3C)
    pei ($3E)
    pei ($40)
    pei ($42)
    pei ($44)
    pei ($46)
    endm

    macro zp_pull
    pla
    sta $46
    pla
    sta $44
    pla
    sta $42
    pla
    sta $40
    pla
    sta $3E
    pla
    sta $3C
    pla
    sta $3A
    pla
    sta $38
    pla
    sta $36
    pla
    sta $34
    pla
    sta $32
    pla
    sta $30
    pla
    sta $2E
    pla
    sta $2C
    pla
    sta $2A
    pla
    sta $28
    pla
    sta $26
    pla
    sta $24
    pla
    sta $22
    pla
    sta $20
    pla
    sta $1E
    pla
    sta $1C
    pla
    sta $1A
    pla
    sta $18
    pla
    sta $16
    pla
    sta $14
    pla
    sta $12
    pla
    sta $10
    pla
    sta $0E
    pla
    sta $0C
    pla
    sta $0A
    pla
    sta $08
    pla
    sta $06
    pla
    sta $04
    pla
    sta $02
    pla
    sta $00
    endm

; Kernel stack top (bank 0).  Must stay under $8000 (see proc.h comment).
K_STACK_TOP = $7FFE

;=============================================================================
; _int_irq: entered via the interrupt trampoline (jml >_int_irq).
;=============================================================================
    global _int_irq
_int_irq:
    sei                     ; defensive (65816 sets I on IRQ anyway)
    rep #$30
    pha
    phx
    phy
    phd
    phb                     ; save original DB on kernel stack
    sep #$20                ; set DB=2 for kernel data access (near ptrs)
    a8
    lda #$02
    pha
    plb
    a16
    rep #$20
    sep #$20                ; M=1 (8-bit) to read 1-byte PB
    lda 12,s                ; PB from CPU push (offset 9 prolog + 3 CPU frame)
    sta _dbg_irq_pb
    rep #$20                ; M=0 (16-bit)
    ldx _proc_ptr
    tsc
    sta !0,x                ; proc_ptr->p_sp = SP (points at saved DB, frame base)
    sta _dbg_irq_sp         ; debug: the SP just saved
    stx _dbg_proc_ptr
    ldx #K_STACK_TOP        ; kernel stack (bank 0, under $8000)
    txs
    lda #20                 ; debug mark: _int_irq entry
    jsl >_dbg_mark
    jsl >_irq_dispatch
    jmp >_restart

;=============================================================================
; _int_brk: native BRK entry (via trampoline).  BRK does NOT set I.
;=============================================================================
    global _int_brk
_int_brk:
    sei
    rep #$30
    pha
    phx
    phy
    phd
    phb                     ; save original DB on kernel stack
    sep #$20                ; set DB=2 for kernel data access (near ptrs)
    a8
    lda #$02
    pha
    plb
    a16
    rep #$20
    sep #$20                ; M=1 (8-bit) to read 1-byte PB
    lda 12,s                ; PB from CPU push (offset 9 prolog + 3 CPU frame)
    sta _dbg_brk_pb
    rep #$20                ; M=0 (16-bit)
    ldx _proc_ptr
    tsc
    sta !0,x
    sta _dbg_brk_sp         ; debug: the SP just saved
    stx _dbg_proc_ptr
    ldx #K_STACK_TOP
    txs
    lda #30                 ; debug mark: _int_brk entry
    jsl >_dbg_mark
    jsl >_brk_dispatch
    jmp >_restart

;=============================================================================
; _restart: run the process proc_ptr points at (also callable from C).
;=============================================================================
    global _restart
_restart:
    phb                     ; save caller's DB
    sep #$20                ; set DB=2 for kernel data access (near ptrs)
    a8
    lda #$02
    pha
    plb
    a16
    rep #$20
    lda _cur_proc
    cmp #$FC19              ; IDLE = -999
    beq _idle
    ldx _proc_ptr
    stx _dbg_proc_ptr
    lda !0,x                ; p_sp
    sta _dbg_restart_sp
    lda >$000E20            ; capture only the FIRST time
    cmp #$AA
    beq cap_done
    ldy _dbg_restart_sp     ; Y = frame base (bank 0, under $8000)
    ldx #0                  ; capture the 13-byte frame to bank-0 $0E00
    phb
    sep #$20                ; push a single 0 byte so the pop below
    a8                      ; vasm: A is now 8-bit (sep is NOT width-tracked)
    lda #0                  ; pairs with the phb 1-for-1
    pha
    plb                     ; DB = 0 so near-abs,Y reads bank 0
cap_loop:
    lda $0000,y
    sta >$000E00,x
    iny
    inx
    cpx #13
    bne cap_loop
    plb                     ; DB = 2 again (pops the phb byte)
    a16
    rep #$20
    lda #$AA
    sta >$000E20
cap_done:
    ; Load frame base from kernel var (DBR=2 here, so near reads hit bank 2).
    ldy _dbg_restart_sp     ; Y = frame base
    ; Save frame base to bank-0 $0E24 via long indexed store ($9F, works).
    ldx #$0024
    tya
    sta >$0E00,X
    ; Switch SP to the process stack (frame lives on bank-0 process stack).
    tya
    tcs                     ; SP = frame base (process stack, bank 0)
    ; Pop prolog registers from the PROCESS stack.
    rep #$20
    a16
    plb                     ; pop DB from prolog
    pld
    ply
    plx
    pla
    ; SP = frame_base + 9.  Advance past 4-byte CPU frame (P, PC, PB).
    tsc
    clc
    adc #4
    tcs                     ; SP = frame_base + 13
    ; Switch DB=0 for frame reads on the process stack (bank 0).
    sep #$20
    a8
    lda #0
    pha
    plb                     ; DB = 0, SP unchanged (push/pop net zero)
    ; Reload frame base from bank-0 save ($0E24).
    ldy $0E24               ; Y = frame base (DB=0, reads bank 0)
    ; -- Build RTL frame directly from process stack (no stash) --
    ; DB=0 so indexed reads reach bank 0.  Y = frame base.
    ; Push PB, PCH, PCL, P so that after PLP pops P, RTL reads
    ; [PCL][PCH][PB] at SP, SP+1, SP+2.
    lda 12,y                ; DB=0: read PB from frame+12
    pha                     ; push PB (highest addr of RTL frame)
    lda 11,y                ; DB=0: read PCH from frame+11
    pha                     ; push PCH
    lda 10,y                ; DB=0: read PCL from frame+10
    pha                     ; push PCL (lowest addr of RTL frame)
    lda 9,y                 ; DB=0: read P from frame+9
    pha                     ; push P (top of stack = PLP source)
    ; Stack (high→low): [P][PB][PCH][PCL]
    ; PLP pops P, SP += 1 → SP points at [PCL][PCH][PB] = RTL frame.
    rep #$20
    a16
    plp                     ; restore flags (pops P)
    rtl                     ; pops PCL, PCH, PB → jumps to PB:PC

_idle:
    cli
    wai
    jmp _idle

;=============================================================================
; _asm_recv: BRK syscall wrapper.  Sets X=src, Y=mptr, A=RECEIVE and traps.
; Returns the kernel's result in A (stored back into the saved frame by
; brk_dispatch).  The nop keeps the resume point valid for both PC+1 and
; PC+2 BRK return semantics (resume lands on nop->rtl or straight on rtl).
;=============================================================================
    global _asm_recv
_asm_recv:
    ldx _sys_src
    ldy _sys_mptr
    lda #2                  ; RECEIVE
    brk
    nop
    rtl

;=============================================================================
; Locking.  Valid in irq/trap context only (callers already run with I=1);
; lock()/restore() are no-ops that document the invariant.
;=============================================================================
    global _lock
_lock:
    sei
    rtl

    global _restore
_restore:
    rtl
