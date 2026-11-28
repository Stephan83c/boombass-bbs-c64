// Écrans du client : connexion, compte, menu, chat, qui est en ligne. Textes en anglais (décision B4).

        .const NOTE_MENU = 24
        .const NOTE_CHAT = 22
        .const VTEXT = "v" + VERSION

// ---------------------------------------------------------------- outils d'écran

// écran vide + bandeau : « boombass.net » à gauche, version à droite, filet en ligne 1
header: {
        :ink(WHITE)
        jsr     clrscr
        :at(1, 0)
        :ink(LIGHTBLUE)
        :print("boombass.net")
        :at(40 - VTEXT.size() - 1, 0)
        :ink(GRAY1)
        :print(VTEXT)
        :ink(GRAY1)
        lda     #1
        ldx     #$40                // filet horizontal
        jsr     hline
        lda     #NOTE_MENU
        sta     note_row
        rts
}

// grand titre de l'écran de connexion
title_screen: {
        jsr     header
        :ink(WHITE)
        :at(12, 5)
        :print("boombass.net BBS")
        :ink(GRAY3)
        :at(6, 7)
        :print("A modern BBS for the C64 Ultimate")
        ldx     #0                  // filet arc-en-ciel sous le titre
l:      lda     #$40
        sta     SCREEN + 9 * 40 + 8,x
        txa
        lsr
        lsr
        and     #7
        tay
        lda     rainbow,y
        sta     COLRAM + 9 * 40 + 8,x
        inx
        cpx     #24
        bne     l
        rts
}
rainbow: .byte 2, 8, 7, 5, 3, 14, 4, 10

// texte p0 (jusqu'à 0 ou '|') dans la ligne de notification, en jaune. Garde la position et la couleur courantes.
show_note: {
        lda     cx
        pha
        lda     cy
        pha
        lda     color
        pha
        lda     scroll_on
        pha
        lda     #0
        sta     scroll_on
        :ink(BLACK)
        lda     note_row
        tax
        jsr     clrrows
        :ink(YELLOW)
        lda     #1
        sta     cx
        ldx     #38
        jsr     print_field
        pla
        sta     scroll_on
        pla
        sta     color
        pla
        sta     cy
        pla
        sta     cx
        rts
}

// message fixe dans la ligne de notification
        .macro note(t) {
        lda     #<s
        sta     p0
        lda     #>s
        sta     p0 + 1
        jsr     show_note
        jmp     o
s:      .text   t
        .byte   0
o:
        }

// Attend une touche en traitant le réseau. A = touche ; A = 0 si la connexion est perdue.
idle_key: {
l:      jsr     GETIN
        cmp     #0
        bne     got
        jsr     poll
        jsr     keepalive
        lda     dead
        beq     l
        lda     #0
got:    rts
}

// lettre de touche ramenée en majuscule ASCII (les touches de fonction et RETURN ne changent pas)
upkey: {
        cmp     #$C1
        bcc     r
        cmp     #$DB
        bcs     r
        and     #$7F
r:      rts
}

// Saisie bloquante dans le champ ed_* (déjà réglé). A = RETURN ou STOP ; A = 0 si la connexion est perdue.
input_field: {
        jsr     ed_clear
        jsr     ed_draw
l:      jsr     idle_key
        cmp     #0
        beq     e
        jsr     ed_key
        cmp     #0
        beq     l
        cmp     #K_RETURN
        beq     e
        cmp     #K_STOP
        bne     l
e:      rts
}

// attend A unités d'horloge ; C = 1 si Q a été tapé entre-temps
wait_or_q: {
        sta     wq_lim
        :tstart(t_wq)
l:      jsr     GETIN
        jsr     upkey
        cmp     #'Q'
        beq     q
        jsr     clock
        sec
        sbc     t_wq
        cmp     wq_lim
        bcc     l
        clc
        rts
q:      sec
        rts
}

// ---------------------------------------------------------------- démarrage, connexion, reconnexion

main:   jsr     title_screen
reconnect:
        ldx     #$FF                // les écrans s'enchaînent par jmp : pile remise à zéro ici et au menu
        txs
        lda     #0
        sta     dead
        sta     kicked
        sta     rxn
        sta     pending
        sta     in_chat
        sta     scroll_on
        jsr     connect
        jsr     tx_reset
        :tx("HELLO|BBSC64|" + VERSION)
        jsr     send_tx
        jsr     wait_reply
        bcs     lj1
        jmp     lost
lj1:
        lda     line
        cmp     #'O'
        beq     lj2
        jmp     lost
lj2:
        ldx     #3
        jsr     field
        jsr     parse_num
        lda     num
        sta     online
        lda     have_creds
        beq     ask
        jsr     do_login            // reconnexion : compte déjà connu
        bcs     go_menu
        lda     dead
        beq     lj3
        jmp     lost
lj3:
ask:    jsr     login_screen
        bcs     lj4
        jmp     lost
lj4:
go_menu: jmp    menu
lost:   jmp     connection_lost

// boucle jusqu'à la connexion au serveur (Q = quitter)
connect: {
        jsr     title_screen
        :ink(GRAY3)
        :at(1, 13)
        :print("Connecting to " + SERVER_HOST + "...")
        jsr     uci_present
        bcc     !+
        jmp     try
!:
        :ink(LIGHTRED)
        :at(1, 15)
        :print("Command Interface not found: enable it")
        :at(1, 16)
        :print("in the Ultimate menu (C64 and cartridge")
        :at(1, 17)
        :print("settings), then reset.")
        jmp     *
try:    jsr     net_open
        bcs     ok
        lda     uci_bloquee
        beq     !+
        jmp     frozen
!:      :ink(LIGHTRED)
        :at(1, 15)
        :print("No answer from the server.")
        :ink(GRAY3)
        :at(1, 16)
        :print("Retrying in 10 seconds (Q = quit).")
        lda     #10 * T_SEC
        jsr     wait_or_q
        bcs     !+
        jmp     connect
!:      jmp     reset
ok:     sta     sock
        :tstart(t_ka)
        rts
}

connection_lost: {
        lda     uci_bloquee
        beq     !+
        jmp     frozen
!:
        lda     dead
        cmp     #2                  // serveur muet : notre socket est encore ouvert, on le ferme
        bne     !+
        lda     sock
        jsr     net_close
        lda     uci_bloquee
        beq     !+
        jmp     frozen
!:      jsr     title_screen
        lda     kicked
        beq     msg
        :ink(YELLOW)
        :at(1, 13)
        :print("You logged in from somewhere else.")
        :ink(GRAY3)
        :at(1, 15)
        :print("Press a key to reconnect.")
!:      jsr     GETIN
        cmp     #0
        beq     !-
        jmp     reconnect
msg:    :ink(YELLOW)
        :at(1, 13)
        :print("Connection lost. Reconnecting...")
        lda     #3 * T_SEC
        jsr     wait
        jmp     reconnect
}

frozen: {
        jsr     title_screen
        :ink(LIGHTRED)
        :at(1, 13)
        :print("The Ultimate no longer answers.")
        :at(1, 14)
        :print("Please switch it off and on again.")
        jmp     *
}

// Déconnexion propre : QUIT, puis on attend que le serveur ferme (on ne ferme soi-même que s'il se tait), puis reset.
logoff: {
        lda     dead
        bne     reset
        jsr     tx_reset
        :tx("QUIT")
        jsr     send_tx
        bcc     reset
        :tstart(t_wq)
l:      jsr     get_line            // BYE puis fermeture par le serveur
        lda     dead
        bne     reset
        :tover(t_wq, 3 * T_SEC)
        bcc     l
        lda     sock
        jsr     net_close
}
reset:  jmp     ($FFFC)

// ---------------------------------------------------------------- compte

// envoie LOGIN avec nick/pass. C = 1 si accepté (unread mis à jour) ; C = 0 : refusé (message dans line) ou perdu (dead)
do_login: {
        jsr     tx_reset
        :tx("LOGIN|")
        :txbuf_(nick)
        :tx("|")
        :txbuf_(pass)
        jsr     send_tx
        jsr     wait_reply
        bcc     ko
        lda     line
        cmp     #'O'
        bne     ko
        ldx     #2
        jsr     field
        jsr     parse_num
        lda     num
        sta     unread
        sec
        rts
ko:     clc
        rts
}

// C = 1 : connecté ; C = 0 : connexion perdue
login_screen: {
again:  jsr     title_screen
        :ink(GRAY3)
        :at(1, 11)
        :print("Online now: ")
        lda     online
        jsr     print_byte
        :ink(WHITE)
        :at(8, 14)
        :print("L")
        :at(8, 15)
        :print("R")
        :at(8, 16)
        :print("Q")
        :ink(LIGHTBLUE)
        :at(11, 14)
        :print("Log in")
        :at(11, 15)
        :print("Register a new account")
        :at(11, 16)
        :print("Quit")
        lda     err_shown
        beq     keys
        lda     #0
        sta     err_shown
        lda     #<errbuf
        sta     p0
        lda     #>errbuf
        sta     p0 + 1
        jsr     show_note
keys:   jsr     idle_key
        cmp     #0
        bne     !+
        clc
        rts
!:      jsr     upkey
        cmp     #'Q'
        bne     !+
        jmp     logoff
!:      cmp     #'L'
        beq     form
        cmp     #'R'
        bne     keys
form:   sta     mode
        lda     #11                 // efface le menu, garde le titre
        ldx     #23
        jsr     clrrows
        :ink(LIGHTBLUE)
        :at(1, 11)
        lda     mode
        cmp     #'R'
        beq     !+
        :print("Log in")
        jmp     fields
!:      :print("New account")
        :ink(ORANGE)
        :at(1, 19)
        :print("Passwords travel unencrypted: do not")
        :at(1, 20)
        :print("reuse one that you use elsewhere.")
        :ink(GRAY3)
        :at(1, 16)
        :print("(3-12 letters, digits or -)")
fields: :ink(WHITE)
        :at(1, 13)
        :print("Nick:")
        :at(1, 15)
        :print("Password:")
        :ink(GRAY3)
        :at(1, 22)
        :print("RETURN = next   STOP = back")
        :ink(YELLOW)
        lda     #12                 // pseudo
        sta     ed_col
        lda     #13
        sta     ed_row
        lda     #12
        sta     ed_max
        lda     #0
        sta     ed_mask
        jsr     input_field
        cmp     #0
        bne     lj5
        jmp     lost
lj5:
        cmp     #K_RETURN
        beq     !+
        jmp     again
!:      ldx     #12
!:      lda     ebuf,x
        sta     nick,x
        dex
        bpl     !-
        lda     #15                 // mot de passe
        sta     ed_row
        lda     #16
        sta     ed_max
        lda     #1
        sta     ed_mask
        jsr     input_field
        cmp     #0
        bne     lj6
        jmp     lost
lj6:
        cmp     #K_RETURN
        beq     !+
        jmp     again
!:      ldx     #16
!:      lda     ebuf,x
        sta     pass,x
        dex
        bpl     !-
        lda     mode
        cmp     #'R'
        beq     reg
        jsr     do_login
        bcs     ok
        lda     dead
        beq     lj7
        jmp     lost
lj7:
        jmp     refused
reg:    jsr     tx_reset
        :tx("REGISTER|")
        :txbuf_(nick)
        :tx("|")
        :txbuf_(pass)
        jsr     send_tx
        jsr     wait_reply
        bcs     lj8
        jmp     lost
lj8:
        lda     line
        cmp     #'O'
        bne     refused
        lda     #0
        sta     unread
ok:     ldx     #1                  // le serveur rend le pseudo avec sa casse d'origine
        jsr     field
        ldy     #0
cpn:    lda     (p0),y
        beq     endn
        cmp     #'|'
        beq     endn
        sta     nick,y
        iny
        cpy     #12
        bne     cpn
endn:   lda     #0
        sta     nick,y
        lda     #1
        sta     have_creds
        sec
        rts
refused: ldx    #2                  // ERR|CODE|message : message gardé pour l'écran suivant
        jsr     field
        ldy     #0
!:      lda     (p0),y
        sta     errbuf,y
        beq     !+
        iny
        cpy     #39
        bne     !-
        lda     #0
        sta     errbuf,y
!:      lda     #1
        sta     err_shown
        jmp     again
lost:   clc
        rts
}

// A = octet écrit en décimal (sans zéros de tête)
print_byte: {
        ldx     #0
        stx     pb_any
        ldy     #100
        jsr     digit
        ldy     #10
        jsr     digit
        ora     #'0'
        jmp     putc
digit:  sty     pb_div
        ldx     #0
l:      cmp     pb_div
        bcc     d
        sbc     pb_div
        inx
        bne     l
d:      pha
        txa
        bne     show
        lda     pb_any
        beq     skip
show:   txa
        ora     #'0'
        jsr     putc
        lda     #1
        sta     pb_any
skip:   pla
        rts
}

// ---------------------------------------------------------------- menu principal

menu: {
        ldx     #$FF
        txs
        lda     #0
        sta     in_chat
        jsr     header
        :ink(WHITE)
        :at(1, 3)
        :print("Welcome, ")
        :ink(YELLOW)
        lda     #<nick
        sta     p0
        lda     #>nick
        sta     p0 + 1
        ldx     #12
        jsr     print_field
        :ink(WHITE)
        :print("!")
        :ink(GRAY3)
        :at(1, 5)
        lda     unread
        bne     !+
        :print("No new mail.")
        jmp     items
!:      :print("New mail: ")
        lda     unread
        jsr     print_byte
items:  :ink(WHITE)
        :at(8, 9)
        :print("F")
        :at(8, 11)
        :print("M")
        :at(8, 13)
        :print("C")
        :at(8, 15)
        :print("D")
        :at(8, 17)
        :print("W")
        :at(8, 19)
        :print("Q")
        :ink(LIGHTBLUE)
        :at(11, 9)
        :print("Forums")
        :at(11, 11)
        :print("Mail")
        :at(11, 13)
        :print("Chat")
        :at(11, 15)
        :print("Downloads")
        :at(11, 17)
        :print("Who's online")
        :at(11, 19)
        :print("Log off")
keys:   jsr     idle_key
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      jsr     upkey               // F7 ne déconnecte pas (touche « retour » partout ailleurs)
        cmp     #'Q'
        bne     !+
        jmp     logoff
!:      cmp     #'C'
        bne     !+
        jmp     chat
!:      cmp     #'W'
        bne     !+
        jmp     who
!:      cmp     #'D'
        bne     !+
        lda     #1
        sta     cur_page
        lda     #0
        sta     sel
        jmp     files
!:      cmp     #'F'
        bne     !+
        lda     #0
        sta     sel
        jmp     forums
!:      cmp     #'M'
        beq     !+
        jmp     keys
!:      lda     #1
        sta     cur_page
        lda     #0
        sta     sel
        jmp     mail
}

// ---------------------------------------------------------------- qui est en ligne

who: {
        jsr     sync
        bcs     lj9
        jmp     lost
lj9:
        jsr     tx_reset
        :tx("WHO")
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(1, 3)
        :print("Who's online")
        lda     #5
        sta     who_row
l:      jsr     wait_reply
        bcs     lj10
        jmp     lost
lj10:
        lda     line
        cmp     #'U'
        bne     end
        lda     who_row
        cmp     #22
        bcs     l                   // écran plein : on ignore la suite
        sta     cy
        lda     #3
        sta     cx
        ldx     #1
        jsr     field
        :ink(YELLOW)
        ldx     #12
        jsr     print_field
        lda     #18
        sta     cx
        :ink(GRAY3)
        ldx     #20
        jsr     print_field
        inc     who_row
        jmp     l
end:    :ink(GRAY3)
        :at(1, 23)
        :print("Press any key.")
        jsr     idle_key
        cmp     #0
        bne     lj11
        jmp     lost
lj11:
        jmp     menu
lost:   jmp     connection_lost
}

// ---------------------------------------------------------------- chat

chat: {
        lda     #0
        sta     room
join:   jsr     sync
        bcs     lj12
        jmp     lost
lj12:
        jsr     header              // écran du chat
        :at(14, 0)
        :ink(WHITE)
        :print("chat #")
        ldx     room
        lda     room_lo,x
        sta     p0
        lda     room_hi,x
        sta     p0 + 1
        ldx     #8
        jsr     print_field
        :ink(GRAY1)
        lda     #NOTE_CHAT
        ldx     #$40
        jsr     hline
        :at(1, NOTE_CHAT)
        :print("F1 room  F7 back")
        lda     #NOTE_CHAT
        sta     note_row
        :ink(GRAY3)
        :at(0, 23)
        :print(">")
        lda     #CHAT_TOP
        sta     chat_y
        lda     #1
        sta     chat_fresh
        jsr     tx_reset            // JOIN|salle : historique en lignes C, puis END
        :tx("JOIN|")
        ldx     room
        lda     room_lo,x
        sta     p0
        lda     room_hi,x
        sta     p0 + 1
        jsr     tx_str
        jsr     send_tx
        lda     #1
        sta     in_chat
l_hist: jsr     wait_reply
        bcs     lj13
        jmp     lost
lj13:
        lda     line
        cmp     #'C'
        bne     !+
        jsr     chat_add
        jmp     l_hist
!:      cmp     #'E'
        bne     l_hist
        lda     line + 1
        cmp     #'N'                // END ; sinon ERR
        beq     edit
        ldx     #2
        jsr     field
        jsr     show_note
edit:   lda     #2
        sta     ed_col
        lda     #23
        sta     ed_row
        lda     #72
        sta     ed_max
        lda     #0
        sta     ed_mask
        :ink(WHITE)
        jsr     ed_clear
        jsr     ed_draw
keys:   jsr     idle_key
        cmp     #0
        bne     lj14
        jmp     lost
lj14:
        jsr     ed_key
        cmp     #0
        beq     keys
        cmp     #K_RETURN
        beq     say
        cmp     #K_F1
        beq     next
        cmp     #K_F7
        beq     back
        cmp     #K_STOP
        beq     back
        jmp     keys
say:    lda     elen
        beq     keys
        jsr     tx_reset
        :tx("SAY|")
        :txbuf_(ebuf)
        jsr     send_tx
        bcs     lj15
        jmp     lost
lj15:
        inc     pending
        :ink(WHITE)
        jsr     ed_clear
        jsr     ed_draw
        jmp     keys
next:   ldx     room
        inx
        cpx     #3
        bcc     !+
        ldx     #0
!:      stx     room
        jmp     join
back:   jsr     sync
        bcs     lj16
        jmp     lost
lj16:
        jsr     tx_reset
        :tx("LEAVE")
        jsr     send_tx
        jsr     wait_reply
        bcs     lj17
        jmp     lost
lj17:
        lda     #0
        sta     in_chat
        jmp     menu
lost:   lda     #0
        sta     in_chat
        jmp     connection_lost
}

// Ajoute à la zone du chat la ligne reçue CHAT|pseudo|texte ou C|pseudo|texte (« * » = message du système).
chat_add: {
        lda     cx                  // la saisie en cours garde sa position
        pha
        lda     cy
        pha
        lda     color
        pha
        lda     #0
        sta     cx
        lda     chat_y
        sta     cy
        lda     #1
        sta     scroll_on
        lda     chat_fresh
        bne     !+
        jsr     chat_newline
!:      ldx     #1
        jsr     field
        ldy     #0
        lda     (p0),y
        cmp     #'*'
        bne     user
        :ink(GRAY2)
        ldx     #2
        jsr     print_field         // « * » puis le texte
        lda     #' '
        jsr     putc
        jsr     print_wrap
        jmp     fin
user:   :ink(CYAN)
        ldx     #12
        jsr     print_field
        lda     #':'
        jsr     putc
        :ink(WHITE)
        lda     #' '
        jsr     putc
        jsr     print_wrap
fin:    lda     cy
        sta     chat_y
        lda     #0
        sta     chat_fresh
        lda     cx
        bne     !+
        lda     #1                  // la ligne s'est terminée pile en colonne 40 : déjà au début d'une ligne neuve
        sta     chat_fresh
!:      lda     #0
        sta     scroll_on
        pla
        sta     color
        pla
        sta     cy
        pla
        sta     cx
        rts
}

// Texte en p0 (jusqu'à 0 ou '|') dans la zone du chat, coupé aux espaces (un mot plus long qu'une ligne est coupé).
print_wrap: {
l:      ldy     #0
        lda     (p0),y
        beq     e
        cmp     #'|'
        beq     e
        cmp     #' '
        bne     word
        jsr     adv                 // espace : pas en début de ligne
        lda     cx
        beq     l
        lda     #' '
        jsr     putc
        jmp     l
word:   ldy     #0                  // longueur du mot
m:      lda     (p0),y
        beq     me
        cmp     #'|'
        beq     me
        cmp     #' '
        beq     me
        iny
        cpy     #40
        bne     m
me:     sty     pw_n
        tya
        clc
        adc     cx
        cmp     #41
        bcc     p
        lda     cx
        beq     p
        jsr     chat_newline
p:      ldy     #0
        lda     (p0),y
        jsr     putc
        jsr     adv
        dec     pw_n
        bne     p
        jmp     l
e:      rts
adv:    inc     p0
        bne     !+
        inc     p0 + 1
!:      rts
}
pw_n:   .byte 0

room_lo: .byte <r_lobby, <r_c64, <r_sid
room_hi: .byte >r_lobby, >r_c64, >r_sid
r_lobby: .text "lobby"
        .byte 0
r_c64:  .text "c64"
        .byte 0
r_sid:  .text "sid"
        .byte 0

// ---------------------------------------------------------------- variables de l'interface
note_row: .byte NOTE_MENU
online:  .byte 0
unread:  .byte 0
have_creds: .byte 0
mode:    .byte 0
err_shown: .byte 0
who_row: .byte 0
room:    .byte 0
chat_y:  .byte 0
chat_fresh: .byte 0
pb_any:  .byte 0
pb_div:  .byte 0
wq_lim:  .byte 0
t_wq:    .word 0
nick:    .fill 13, 0
pass:    .fill 17, 0
errbuf:  .fill 40, 0
