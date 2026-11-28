// Écran : jeu minuscule de la ROM, texte ASCII du protocole converti en codes écran, saisie d'une ligne.

        .const SCREEN = $C000           // banque VIC 3 : écran $C000, jeu de caractères en RAM $C800
        .const CHARSET = $C800
        .const COLRAM = $D800
        .const BLACK = 0
        .const WHITE = 1
        .const CYAN = 3
        .const GREEN = 5
        .const YELLOW = 7
        .const ORANGE = 8
        .const LIGHTRED = 10
        .const GRAY1 = 11
        .const GRAY2 = 12
        .const LIGHTGREEN = 13
        .const LIGHTBLUE = 14
        .const GRAY3 = 15

        .const K_RETURN = $0D
        .const K_DEL = $14
        .const K_STOP = $03
        .const K_F1 = $85
        .const K_F3 = $86
        .const K_F5 = $87
        .const K_F7 = $88
        .const GETIN = $FFE4

        .macro at(x, y) {
        lda     #x
        sta     cx
        lda     #y
        sta     cy
        }
        .macro ink(c) {
        lda     #c
        sta     color
        }
        // texte ASCII littéral (fini par 0 dans le code, après le JSR)
        .macro print(t) {
        jsr     print_inline
        .text   t
        .byte   0
        }

screen_init: {
        lda     #BLACK
        sta     $D020
        sta     $D021
        sei                         // jeu minuscule de la ROM ($D800) recopié en $C800
        lda     #$33
        sta     $01
        ldx     #0
l_ch:   .for (var k = 0; k < 8; k++) {
        lda     $D800 + k * $100,x
        sta     CHARSET + k * $100,x
        }
        inx
        bne     l_ch
        lda     #$36
        sta     $01
        cli
        ldx     #0                  // glyphes du titre géant sur les codes libres
l_bg:   lda     big_code,x
        sta     s0                  // s0 = CHARSET + code * 8
        lda     #0
        sta     s0 + 1
        .for (var k = 0; k < 3; k++) {
        asl     s0
        rol     s0 + 1
        }
        lda     s0 + 1
        clc
        adc     #>CHARSET
        sta     s0 + 1
        txa                         // s1 = big_chars + x * 8
        sta     s1
        lda     #0
        sta     s1 + 1
        .for (var k = 0; k < 3; k++) {
        asl     s1
        rol     s1 + 1
        }
        lda     s1
        clc
        adc     #<big_chars
        sta     s1
        lda     s1 + 1
        adc     #>big_chars
        sta     s1 + 1
        ldy     #7
!:      lda     (s1),y
        sta     (s0),y
        dey
        bpl     !-
        inx
        cpx     #BIG_N
        bne     l_bg
        lda     $DD00               // banque VIC 3 ($C000-$FFFF)
        and     #$FC
        sta     $DD00
        lda     #$02                // écran $C000 (bits 7-4 = 0), caractères $C800 (bits 3-1 = 1 : 2 Ko)
        sta     $D018
        lda     #>SCREEN            // pour le KERNAL (curseur de l'éditeur d'écran, inutilisé)
        sta     $0288
        lda     #$80                // SHIFT + C= ne change plus de jeu
        sta     $0291
        lda     #0
        sta     scroll_on
        lda     #WHITE
        sta     color
        jmp     clrscr
}

clrscr: {
        ldx     #0
l:      lda     #32
        sta     SCREEN,x
        sta     SCREEN + $100,x
        sta     SCREEN + $200,x
        sta     SCREEN + $2E8,x
        lda     color
        sta     COLRAM,x
        sta     COLRAM + $100,x
        sta     COLRAM + $200,x
        sta     COLRAM + $2E8,x
        inx
        bne     l
        lda     #0
        sta     cx
        sta     cy
        rts
}

// scr/clr = case (cx, cy). Garde X et Y.
setpos: {
        sty     ysave
        ldy     cy
        lda     rowlo,y
        clc
        adc     cx
        sta     scr
        sta     clr
        lda     rowhi,y
        adc     #0
        sta     scr + 1
        clc
        adc     #>(COLRAM - SCREEN)
        sta     clr + 1
        ldy     ysave
        rts
}

// A = caractère ASCII -> code écran du jeu minuscule
asc2scr: {
        cmp     #32
        bcc     q
        cmp     #64
        bcc     d
        beq     at_
        cmp     #91
        bcc     d                   // A-Z : 65-90, majuscules dans le jeu minuscule
        cmp     #96
        bcc     s64                 // [ \ ] ^ _ -> 27-31
        beq     q
        cmp     #123
        bcs     q
        sec                         // a-z -> 1-26
        sbc     #96
d:      rts
s64:    sec
        sbc     #64
        rts
at_:    lda     #0
        rts
q:      lda     #63
        rts
}

// A = caractère ASCII : écrit en (cx, cy), couleur color (+ inverse si rvs), puis avance. Garde X et Y.
putc: {
        jsr     asc2scr
        ora     rvs
        pha
        jsr     setpos
        sty     ysave
        ldy     #0
        pla
        sta     (scr),y
        lda     color
        sta     (clr),y
        ldy     ysave
        inc     cx
        lda     cx
        cmp     #40
        bcc     x
        lda     #0
        sta     cx
        lda     scroll_on
        beq     plain
        jmp     chat_newline
plain:  lda     cy
        cmp     #24
        bcs     x
        inc     cy
x:      rts
}

// texte ASCII après le JSR, fini par 0
print_inline: {
        pla
        sta     p1
        pla
        sta     p1 + 1
        sty     ysave2
l:      inc     p1
        bne     r
        inc     p1 + 1
r:      ldy     #0
        lda     (p1),y
        beq     e
        jsr     putc
        jmp     l
e:      lda     p1 + 1
        pha
        lda     p1
        pha
        ldy     ysave2
        rts
}
ysave2: .byte 0

// Texte en p0 jusqu'à 0 ou '|' (non écrit), X caractères au plus ; p0 avance après le séparateur (reste sur le 0).
print_field: {
        stx     pf_max
l:      ldy     #0
        lda     (p0),y
        beq     e
        inc     p0
        bne     !+
        inc     p0 + 1
!:      cmp     #'|'
        beq     e
        ldx     pf_max
        beq     l                   // limite atteinte : on saute le reste du champ
        dec     pf_max
        jsr     putc
        jmp     l
e:      rts
}
pf_max: .byte 0

// Efface les lignes A à X comprises (couleur color), curseur au début de la ligne A.
clrrows: {
        sta     cy
        stx     cr_last
        lda     #0
        sta     cx
        lda     cy
        pha
l:      jsr     setpos
        ldy     #39
!:      lda     #32
        sta     (scr),y
        lda     color
        sta     (clr),y
        dey
        bpl     !-
        lda     cy
        cmp     cr_last
        beq     e
        inc     cy
        jmp     l
e:      pla
        sta     cy
        rts
}
cr_last: .byte 0

// Ligne A remplie du caractère X (code écran), couleur color.
hline: {
        sta     cy
        stx     hl_ch
        lda     #0
        sta     cx
        jsr     setpos
        ldy     #39
l:      lda     hl_ch
        sta     (scr),y
        lda     color
        sta     (clr),y
        dey
        bpl     l
        rts
}
hl_ch:  .byte 0

// ---------------------------------------------------------------- zone de défilement (chat)
        .const CHAT_TOP = 2
        .const CHAT_BOT = 21

// passe à la ligne suivante dans la zone ; en bas, fait défiler la zone d'une ligne
chat_newline: {
        lda     #0
        sta     cx
        lda     cy
        cmp     #CHAT_BOT
        bcs     scroll
        inc     cy
        rts
scroll: stx     xsave
        sty     ysave
        ldx     #CHAT_TOP
l:      lda     rowlo,x             // s0 = ligne x, s1 = ligne x+1
        sta     s0
        lda     rowhi,x
        sta     s0 + 1
        lda     rowlo + 1,x
        sta     s1
        lda     rowhi + 1,x
        sta     s1 + 1
        ldy     #39
!:      lda     (s1),y
        sta     (s0),y
        dey
        bpl     !-
        lda     s0 + 1              // même chose en mémoire couleur
        clc
        adc     #>(COLRAM - SCREEN)
        sta     s0 + 1
        lda     s1 + 1
        clc
        adc     #>(COLRAM - SCREEN)
        sta     s1 + 1
        ldy     #39
!:      lda     (s1),y
        sta     (s0),y
        dey
        bpl     !-
        inx
        cpx     #CHAT_BOT
        bne     l
        lda     rowlo + CHAT_BOT    // dernière ligne vide
        sta     s0
        lda     rowhi + CHAT_BOT
        sta     s0 + 1
        ldy     #39
        lda     #32
!:      sta     (s0),y
        dey
        bpl     !-
        lda     #CHAT_BOT
        sta     cy
        ldx     xsave
        ldy     ysave
        rts
}

// ---------------------------------------------------------------- saisie d'une ligne
// Champ : départ (ed_col, ed_row), ed_max caractères (peut déborder sur la ligne suivante), ed_mask = 1 : affiche des '*'.
// Le texte (ASCII) est dans ebuf, longueur elen, fini par 0.

// redessine le champ : texte, curseur (case inverse), reste effacé
ed_draw: {
        lda     ed_col
        sta     cx
        lda     ed_row
        sta     cy
        lda     #0
        sta     scroll_on
        ldx     #0
l:      cpx     elen
        beq     cur
        lda     ebuf,x
        ldy     ed_mask
        beq     !+
        lda     #'*'
!:      jsr     putc
        inx
        bne     l
cur:    lda     #$80
        sta     rvs
        lda     #' '
        jsr     putc
        lda     #0
        sta     rvs
        inx
l2:     cpx     ed_max
        beq     !+
        bcs     e
!:      lda     #' '
        jsr     putc
        inx
        bne     l2
e:      rts
}

ed_clear: {
        lda     #0
        sta     elen
        sta     ebuf
        rts
}

// A = touche (PETSCII de GETIN). Les caractères et DEL modifient ebuf et redessinent : A = 0 au retour.
// Les autres touches (RETURN, F1-F8, STOP…) sont rendues telles quelles dans A.
ed_key: {
        cmp     #K_DEL
        bne     notdel
        ldx     elen
        beq     done
        dex
        stx     elen
        lda     #0
        sta     ebuf,x
        jsr     ed_draw
done:   lda     #0
        rts
notdel: jsr     pet2asc
        bcs     other
        ldx     elen
        cpx     ed_max
        bcs     done
        sta     ebuf,x
        inx
        stx     elen
        lda     #0
        sta     ebuf,x
        jsr     ed_draw
        lda     #0
        rts
other:  lda     ed_last
        rts
}

// A = PETSCII -> ASCII du protocole, C = 0 ; C = 1 si ce n'est pas un caractère permis (A = touche d'origine dans ed_last)
pet2asc: {
        sta     ed_last
        cmp     #32
        bcc     no
        cmp     #64
        bcc     yes                 // espace, chiffres, ponctuation
        beq     yes                 // @
        cmp     #91
        bcc     low                 // $41-$5A : lettres non décalées = minuscules
        cmp     #'['
        beq     yes
        cmp     #']'
        beq     yes
        cmp     #$C1
        bcc     no
        cmp     #$DB
        bcs     no
        and     #$7F                // $C1-$DA : lettres décalées = majuscules
yes:    clc
        rts
low:    ora     #$20
        clc
        rts
no:     sec
        rts
}

#import "big.inc"

// ---------------------------------------------------------------- tables, variables
rowlo:  .fill 25, <(SCREEN + i * 40)
rowhi:  .fill 25, >(SCREEN + i * 40)
rvs:    .byte 0
scroll_on: .byte 0
ed_col: .byte 0
ed_row: .byte 0
ed_max: .byte 0
ed_mask: .byte 0
ed_last: .byte 0
elen:   .byte 0
ebuf:   .fill 80, 0
