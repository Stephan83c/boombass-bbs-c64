// Chargeur de programme, recopié dans le tampon cassette ($033C) puis lancé : programme lu en RUN_BUF, placé à son
// adresse (cs_dst, cs_cnt octets), C64 remis dans un état propre, puis RUN (programme en $0801) ou saut (cs_jmp).
// Partagé par files.asm (R dans les téléchargements) et tests/runtest.asm (banc VICE).

cass_img:
        .pseudopc CASS {
cass_code:
        sei
        lda     #<RUN_BUF           // $FB/$FC source, $FD/$FE destination, $F7/$F8 compte
        sta     $FB
        lda     #>RUN_BUF
        sta     $FC
        lda     cs_dst
        sta     $FD
        lda     cs_dst + 1
        sta     $FE
        lda     cs_cnt
        sta     $F7
        lda     cs_cnt + 1
        sta     $F8
        ldy     #0
cl:     lda     ($FB),y             // ROM BASIC coupée ($01 = $36) : la source en $A000-$BFFF est lisible
        sta     ($FD),y
        inc     $FB
        bne     !+
        inc     $FC
!:      inc     $FD
        bne     !+
        inc     $FE
!:      lda     $F7
        bne     !+
        dec     $F8
!:      dec     $F7
        lda     $F7
        ora     $F8
        bne     cl
        lda     #$37                // configuration normale
        sta     $01
        ldx     #$FF
        txs
        lda     #$04                // écran du KERNAL en $0400 (le BBS l'avait mis en $C000)
        sta     $0288
        lda     #0
        sta     $D015               // sprites éteints
        sta     $D418               // SID muet
        sta     $C6                 // tampon clavier vide
        jsr     $FDA3               // IOINIT : CIA, banque VIC 0
        jsr     $FD15               // RESTOR : vecteurs du KERNAL
        jsr     $FF5B               // CINT : écran et VIC
        cli
        lda     cs_dst              // programme BASIC en $0801 : RUN
        cmp     #$01
        bne     mc
        lda     cs_dst + 1
        cmp     #$08
        bne     mc
        jsr     $E453               // vecteurs du BASIC
        jsr     $E3BF               // mémoire du BASIC (page zéro, CHRGET, pointeurs)
        lda     #0
        sta     $0800
        lda     cs_end
        sta     $2D
        lda     cs_end + 1
        sta     $2E
        jsr     $A659               // CLR (et pointeur de texte au début)
        jsr     $A533               // chaînage des lignes
        jmp     $A7AE               // exécution (RUN)
mc:     jmp     (cs_jmp)
cs_dst: .word 0
cs_cnt: .word 0
cs_end: .word 0
cs_jmp: .word 0
cass_end:
        }
        .errorif cass_end > $03FC, "chargeur trop grand pour le tampon cassette"
