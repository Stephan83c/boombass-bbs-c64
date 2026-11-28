// Protocole par lignes au-dessus de net.asm : réception découpée en lignes, envoi, attente d'une réponse,
// messages non sollicités (CHAT, NOTE, BYE). Voir docs/protocole.md.
//
// dead : 0 = connexion vivante ; 1 = fermée par le serveur ou Ultimate muet (ne plus toucher au socket) ;
//        2 = serveur muet dans le délai (socket encore ouvert : à fermer) ; 3 = BYE reçu (le serveur ferme).
// pending : réponses attendues à des commandes envoyées sans attendre (SAY, PING).

        .const LINE_MAX = 190
        .const RX_READ_MAX = 135        // on ne lit plus si le tampon contient déjà une ligne trop longue

// C = 1 : une ligne complète est dans `line` (sans LF ni CR, finie par 0). C = 0 : rien pour l'instant (voir dead).
get_line: {
        jsr     scan_lf
        bcs     got
        lda     dead
        bne     none
        lda     rxn
        cmp     #RX_READ_MAX + 1
        bcc     rd
        lda     #0                  // ligne trop longue sans fin : jetée
        sta     rxn
rd:     lda     sock
        jsr     net_read
        bcs     died
        cmp     #0
        beq     none
        sta     gl_n
        ldx     #0
        ldy     rxn
cp:     lda     RDATA,x
        sta     rxbuf,y
        iny
        inx
        cpx     gl_n
        bne     cp
        sty     rxn
        jsr     scan_lf
        bcs     got
none:   clc
        rts
died:   lda     #1
        sta     dead
        clc
        rts
got:    sec
        rts
}

// cherche un LF dans rxbuf ; si trouvé, copie la ligne dans `line` et retire-la du tampon (C = 1)
scan_lf: {
        ldx     #0
l:      cpx     rxn
        beq     no
        lda     rxbuf,x
        cmp     #10
        beq     found
        inx
        bne     l
no:     clc
        rts
found:  stx     lf_pos
        ldy     #0
        ldx     #0
c:      cpx     lf_pos
        beq     term
        lda     rxbuf,x
        inx
        cmp     #13
        beq     c
        cpy     #LINE_MAX
        bcs     c
        sta     line,y
        iny
        jmp     c
term:   lda     #0
        sta     line,y
        ldx     lf_pos
        inx
        ldy     #0
s:      cpx     rxn
        beq     sd
        lda     rxbuf,x
        sta     rxbuf,y
        inx
        iny
        jmp     s
sd:     sty     rxn
        sec
        rts
}

// ---------------------------------------------------------------- envoi
tx_reset: {
        lda     #0
        sta     txn
        rts
}

// A = caractère ajouté à txbuf (ignoré si plein). Garde Y.
tx_char: {
        ldx     txn
        cpx     #LINE_MAX
        bcs     e
        sta     txbuf,x
        inc     txn
e:      rts
}

// ajoute le texte qui suit le JSR (fini par 0)
tx_inline: {
        pla
        sta     p1
        pla
        sta     p1 + 1
l:      inc     p1
        bne     r
        inc     p1 + 1
r:      ldy     #0
        lda     (p1),y
        beq     e
        jsr     tx_char
        jmp     l
e:      lda     p1 + 1
        pha
        lda     p1
        pha
        rts
}
        .macro tx(t) {
        jsr     tx_inline
        .text   t
        .byte   0
        }

// ajoute le texte en p0 (fini par 0)
tx_str: {
        ldy     #0
l:      lda     (p0),y
        beq     e
        jsr     tx_char
        iny
        bne     l
e:      rts
}
        .macro txbuf_(b) {
        lda     #<b
        sta     p0
        lda     #>b
        sta     p0 + 1
        jsr     tx_str
        }

// ajoute LF et envoie txbuf par morceaux de 120 octets au plus. C = 1 si tout est parti.
send_tx: {
        lda     dead
        bne     ko
        ldx     txn
        lda     #10
        sta     txbuf,x
        inx
        stx     txn
        lda     #0
        sta     tx_off
l:      lda     txn
        sec
        sbc     tx_off
        beq     done
        cmp     #121
        bcc     !+
        lda     #120
!:      sta     tx_chunk
        ldy     #0
        ldx     tx_off
cp:     lda     txbuf,x
        sta     WDATA,y
        inx
        iny
        cpy     tx_chunk
        bne     cp
        stx     tx_off
        ldx     tx_chunk
        lda     sock
        jsr     net_write
        bcc     fail
        jmp     l
done:   :tstart(t_ka)
        sec
        rts
fail:   lda     #1                  // refusé : socket considéré comme perdu (on n'y touche plus)
        sta     dead
ko:     clc
        rts
}

// ---------------------------------------------------------------- réception
// C = 1 si `line` commence par CHAT|, NOTE| ou BYE| (message non sollicité)
is_push: {
        lda     line
        cmp     #'C'
        bne     n
        lda     line + 1
        cmp     #'H'
        beq     y
        bne     no
n:      cmp     #'N'
        bne     b
        lda     line + 1
        cmp     #'O'
        beq     y
        bne     no
b:      cmp     #'B'
        bne     no
        lda     line + 1
        cmp     #'Y'
        beq     y
no:     clc
        rts
y:      sec
        rts
}

handle_push: {
        lda     line
        cmp     #'B'
        beq     bye
        cmp     #'N'
        beq     note
        lda     in_chat             // CHAT : seulement dans l'écran de chat
        beq     r
        jmp     chat_add
note:   lda     line + 9            // NOTE|NEW MAIL ... : un courrier non lu de plus
        cmp     #'M'
        bne     !+
        inc     unread
!:      ldx     #1
        jsr     field
        jmp     show_note
bye:    lda     #3
        sta     dead
        lda     line + 4            // BYE|LOGGED IN ELSEWHERE
        cmp     #'L'
        bne     r
        lda     #1
        sta     kicked
r:      rts
}

// réponse à une commande envoyée sans attendre : seules les erreurs s'affichent
async_line: {
        lda     line
        cmp     #'E'
        bne     r
        lda     line + 1
        cmp     #'R'
        bne     r
        ldx     #2
        jsr     field
        jmp     show_note
r:      rts
}

// Attend la prochaine ligne qui n'est pas un message non sollicité (traités au passage). 10 s.
// C = 1 : elle est dans `line`. C = 0 : connexion perdue (dead).
wait_reply: {
        :tstart(t_wait)
l:      jsr     get_line
        bcs     got
        lda     dead
        bne     ko
        :tover(t_wait, 10 * T_SEC)
        bcc     l
        lda     #2
        sta     dead
ko:     clc
        rts
got:    jsr     is_push
        bcc     mine
        jsr     handle_push
        lda     dead
        bne     ko
        jmp     l
mine:   sec
        rts
}

// traite toutes les lignes déjà arrivées (boucles d'attente de touche)
poll: {
l:      jsr     get_line
        bcc     e
        jsr     is_push
        bcc     mine
        jsr     handle_push
        jmp     l
mine:   jsr     async_line
        lda     pending
        beq     l
        dec     pending
        jmp     l
e:      rts
}

// attend les réponses en suspens avant une commande synchrone. C = 0 si la connexion est perdue.
sync: {
l:      lda     pending
        beq     ok
        jsr     wait_reply
        bcc     ko
        jsr     async_line
        dec     pending
        jmp     l
ok:     sec
        rts
ko:     clc
        rts
}

// PING si rien n'a été envoyé depuis 60 s (le serveur coupe après 300 s d'inactivité)
keepalive: {
        lda     dead
        bne     r
        :tover(t_ka, 60 * T_SEC)
        bcc     r
        jsr     tx_reset
        :tx("PING")
        jsr     send_tx
        bcc     r
        inc     pending
r:      rts
}

// p0 = début du champ X (0 = commande) de `line`
field: {
        lda     #<line
        sta     p0
        lda     #>line
        sta     p0 + 1
        cpx     #0
        beq     e
l:      ldy     #0
        lda     (p0),y
        beq     e
        inc     p0
        bne     !+
        inc     p0 + 1
!:      cmp     #'|'
        bne     l
        dex
        bne     l
e:      rts
}

// num = nombre décimal en p0 (s'arrête au premier caractère qui n'est pas un chiffre)
parse_num: {
        lda     #0
        sta     num
        sta     num + 1
        ldy     #0
l:      lda     (p0),y
        sec
        sbc     #'0'
        cmp     #10
        bcs     e
        pha
        lda     num                 // num = num * 10 + chiffre
        asl
        sta     pn_t
        lda     num + 1
        rol
        sta     pn_t + 1
        asl     num
        rol     num + 1
        asl     num
        rol     num + 1
        asl     num
        rol     num + 1
        lda     num
        clc
        adc     pn_t
        sta     num
        lda     num + 1
        adc     pn_t + 1
        sta     num + 1
        pla
        clc
        adc     num
        sta     num
        lda     num + 1
        adc     #0
        sta     num + 1
        iny
        bne     l
e:      rts
}

// ---------------------------------------------------------------- variables
sock:    .byte 0
dead:    .byte 0
kicked:  .byte 0
pending: .byte 0
in_chat: .byte 0
rxn:     .byte 0
gl_n:    .byte 0
lf_pos:  .byte 0
txn:     .byte 0
tx_off:  .byte 0
tx_chunk: .byte 0
pn_t:    .word 0
t_wait:  .word 0
t_ka:    .word 0
rxbuf:   .fill 256, 0
line:    .fill LINE_MAX + 1, 0
txbuf:   .fill LINE_MAX + 2, 0
