// Écrans du client : connexion, compte, menu, chat, qui est en ligne. Textes en anglais (décision B4).

        .const NOTE_MENU = 24
        .const NOTE_CHAT = 22
        .const VTEXT = "v" + VERSION
        .const WHO_SEC = 8                        // Who's online : liste redemandée toutes les 8 s

// ---------------------------------------------------------------- outils d'écran

// ---------------------------------------------------------------- thème (style du SID Jukebox)
// Fond noir, titre géant « boombass.net » dont l'arc-en-ciel défile (accueil et menu), filets arc-en-ciel,
// textes bleu clair, touches en blanc, aides en gris.
        .const LOGO_W = BIG_W + 2 + 12          // « BBS » géant, 2 colonnes, « boombass.net »
        .const LOGO_COL = 1                     // calé à gauche, en haut de l'écran
        .const SMALL_COL = LOGO_COL + BIG_W + 2

// écran vide + bandeau des écrans intérieurs : « boombass.net » en lettres de couleur, version à droite,
// filet arc-en-ciel en ligne 1
header: {
        lda     #0
        sta     logo_on
        :ink(WHITE)
        jsr     clrscr
        :at(1, 0)
        ldx     #0
l:      lda     hd_text,x
        beq     e
        ldy     hd_col,x
        sty     color
        jsr     putc
        inx
        bne     l
e:      jsr     draw_version
        lda     #1
        jsr     rainbow_line
        lda     #23                 // filet du bas (cadre des écrans intérieurs)
        jsr     rainbow_line
        lda     #NOTE_MENU
        sta     note_row
        rts
}
// version en haut à droite (en-tête des écrans intérieurs, accueil et menu)
draw_version: {
        :at(40 - VTEXT.size() - 1, 0)
        :ink(GRAY1)
        :print(VTEXT)
        rts
}
hd_text: .text  "boombass.net"
        .byte   0
hd_col: .byte   10, 4, 14, 3, 5, 7, 8, 2, 1, 10, 4, 14

// ligne A : filet dont la couleur change toutes les 5 colonnes (huit couleurs de l'arc-en-ciel)
rainbow_line: {
        ldx     #$40
        jsr     hline               // (couleurs posées juste après)
        ldy     #39
l:      lda     rl_cols,y
        sta     (clr),y
        dey
        bpl     l
        rts
}
// dégradé des vu-mètres du SID Jukebox v2.0 (player.asm, vucolors), une couleur par colonne
rl_cols: .byte  4, 4, 4, 4, 4, 6, 6, 6, 6, 14, 14, 14, 14, 3, 3, 3, 3, 5, 5, 5
        .byte   5, 13, 13, 13, 13, 7, 7, 7, 7, 8, 8, 8, 8, 8, 2, 2, 2, 2, 2, 2

// titre géant en ligne A (3 lignes), couleurs animées ensuite par anim
draw_logo: {
        sta     logo_row
        .for (var r = 0; r < 3; r++) {
        lda     logo_row
        clc
        adc     #r
        sta     cy
        lda     #LOGO_COL
        sta     cx
        jsr     setpos
        ldy     #0
!:      lda     big_map + r * BIG_W,y
        sta     (scr),y
        iny
        cpy     #BIG_W
        bne     !-
        }
        lda     #SMALL_COL          // « boombass.net » sur la ligne du bas du titre
        sta     cx
        jsr     setpos
        ldy     #0
!:      lda     hd_text,y
        beq     !+
        jsr     asc2scr
        sta     (scr),y
        iny
        bne     !-
!:      lda     #1
        sta     logo_on
        jmp     logo_colors
}

// couleurs du titre : une couleur par lettre géante (2 colonnes), puis une par petite lettre, décalées de anim_ph
logo_colors: {
        lda     logo_row
        sta     cy
        lda     #LOGO_COL
        sta     cx
        jsr     setpos
        ldy     #0
l:      tya
        lsr
        clc
        adc     anim_ph
        and     #7
        tax
        lda     rainbow,x
        sta     (clr),y
        tax                         // même couleur sur les 3 lignes
        tya
        pha
        clc
        adc     #40
        tay
        txa
        sta     (clr),y
        tya
        clc
        adc     #40
        tay
        txa
        sta     (clr),y
        pla
        tay
        iny
        cpy     #BIG_W
        bne     l
        lda     logo_row            // petites lettres (ligne du bas)
        clc
        adc     #2
        sta     cy
        lda     #SMALL_COL
        sta     cx
        jsr     setpos
        ldy     #0
l2:     tya
        clc
        adc     #BIG_W / 2
        adc     anim_ph
        and     #7
        tax
        lda     rainbow,x
        sta     (clr),y
        iny
        cpy     #12
        bne     l2
        rts
}

// fait défiler l'arc-en-ciel du titre (appelé dans les attentes de touche) : un pas tous les 4/60 s
anim: {
        lda     logo_on
        beq     r
        lda     $A2                 // horloge du KERNAL (60 tops par seconde)
        sec
        sbc     anim_t
        cmp     #4
        bcc     r
        lda     $A2
        sta     anim_t
        dec     anim_ph
        lda     cx                  // la position d'écriture courante ne change pas
        pha
        lda     cy
        pha
        jsr     logo_colors
        pla
        sta     cy
        pla
        sta     cx
r:      rts
}

// texte centré (ASCII littéral) en ligne y
        .macro center(y, t) {
        :at((40 - t.size()) / 2, y)
        :print(t)
        }

// écran d'accueil (connexion, compte) : titre géant, filet, sous-titre
title_screen: {
        jsr     header
        :ink(WHITE)                 // pas de bandeau : écran plein
        jsr     clrscr
        lda     #0
        jsr     draw_logo
        jsr     draw_version
        lda     #4
        jsr     rainbow_line
        :ink(LIGHTBLUE)
        :center(7, "the BBS for the C64 Ultimate")
        rts
}
rainbow: .byte 10, 4, 14, 3, 5, 7, 8, 2  // arc-en-ciel du logo du jukebox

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
l:      jsr     anim
        jsr     GETIN
        cmp     #0
        bne     got
        jsr     poll
        jsr     keepalive
        lda     dead
        beq     l
        lda     #0
got:    rts
}

// comme idle_key, mais C = 1 (sans touche) après WHO_SEC secondes ; sinon C = 0 et A = touche, ou 0 si perdue
idle_key_timed: {
        :tstart(t_ikt)
l:      jsr     anim
        jsr     GETIN
        cmp     #0
        bne     got
        jsr     poll
        jsr     keepalive
        lda     dead
        bne     ko
        :tover(t_ikt, WHO_SEC * T_SEC)
        bcc     l
        rts
ko:     lda     #0
got:    clc
        rts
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
l:      jsr     anim
        jsr     GETIN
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
        jsr     creds_load          // identifiants enregistrés sur la carte ?
        bcc     reconnect
        lda     #1
        sta     auto_try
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
        lda     auto_try            // premier démarrage avec identifiants enregistrés : 2 s pour choisir un autre compte
        beq     relog
        lda     #0
        sta     auto_try
        jsr     auto_prompt
        bcc     ask
relog:  jsr     do_login            // connexion automatique, ou reconnexion : compte déjà connu
        bcs     go_menu
        lda     dead
        beq     lj3
        jmp     lost
lj3:    lda     #0                  // refusé (mot de passe changé ?) : retour à l'accueil avec le message
        sta     have_creds
        ldx     #2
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
ask:    jsr     login_screen
        bcs     lj4
        jmp     lost
lj4:    jsr     offer_auto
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
        ldx     fails               // pannes à la suite : on espace les tentatives (3 s, 10 s, puis 20 s)
        cpx     #2
        bcc     !+
        lda     #10 * T_SEC
        jsr     wait
        ldx     #1
!:      lda     backoff,x
        jsr     wait
        lda     fails
        cmp     #2
        bcs     !+
        inc     fails
!:      jmp     reconnect
}

// Une commande UCI a dépassé son délai (uci_bloquee). Souvent l'Ultimate n'était qu'en retard (vu au redémarrage du
// serveur) : on attend son retour au repos ($DF1C = $00, $DF1D = $C9), 30 s au plus, puis on se reconnecte sans toucher
// à l'ancien socket. Arrêt définitif seulement si elle reste occupée ($15 = vraiment bloquée : couper le courant) ou
// après FRZ_MAX blocages sans passer par le menu.
        .const FRZ_MAX = 5
frozen: {
        lda     #1                  // ancien socket : on n'y touche plus
        sta     dead
        inc     frz
        lda     frz
        cmp     #FRZ_MAX + 1
        bcs     stop
        jsr     title_screen
        :ink(YELLOW)
        :at(1, 13)
        :print("The Ultimate is busy. Please wait...")
        :tstart(t_frz)
l:      jsr     anim
        lda     UCI_CTRL
        bne     !+
        lda     UCI_CMD
        cmp     #$C9
        beq     idle
!:      :tover(t_frz, 30 * T_SEC)
        bcc     l
        jmp     stop
idle:   lda     #0
        sta     uci_bloquee
        jmp     connection_lost     // « Connection lost. Reconnecting... », délais habituels
stop:   jsr     title_screen
        :ink(LIGHTRED)
        :at(1, 13)
        :print("The Ultimate no longer answers.")
        :at(1, 14)
        :print("Please switch it off and on again.")
        jmp     *
}

// Déconnexion propre : QUIT, puis on attend que le serveur ferme (on ne ferme soi-même que s'il se tait), puis reset.
logoff: {
        jsr     net_quit
}
reset:  jmp     ($FFFC)

// Déconnexion propre sans reset : QUIT, puis on attend que le serveur ferme ; on ne ferme soi-même que s'il se tait.
// Après l'appel, plus aucun socket ouvert (dead = 1 pour le reste du programme).
net_quit: {
        lda     dead
        bne     done
        jsr     tx_reset
        :tx("QUIT")
        jsr     send_tx
        bcc     done
        :tstart(t_wq)
l:      jsr     get_line            // BYE puis fermeture par le serveur
        lda     dead
        bne     done
        :tover(t_wq, 3 * T_SEC)
        bcc     l
        lda     sock
        jsr     net_close
done:   lda     #1
        sta     dead
        rts
}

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
        :ink(GRAY2)
        :at(13, 9)
        :print("Online now: ")
        lda     online
        jsr     print_byte
        :ink(WHITE)
        :at(10, 12)
        :print("1")
        :at(10, 14)
        :print("2")
        :at(10, 16)
        :print("3")
        :ink(LIGHTBLUE)
        :at(13, 12)
        :print("Log in")
        :at(13, 14)
        :print("Register a new account")
        :at(13, 16)
        :print("Quit")
        lda     saved
        beq     !+
        :ink(WHITE)
        :at(10, 18)
        :print("4")
        :ink(LIGHTBLUE)
        :at(13, 18)
        :print("Forget saved login")
!:      lda     #23
        jsr     rainbow_line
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
        cmp     #'1'                // chiffres : 1 = L, 2 = R, 3 = Q, 4 = X (oublier)
        bcc     nod
        cmp     #'5'
        bcs     nod
        sbc     #'1' - 1            // (C = 0 : on retire '1')
        tax
        lda     login_map,x
nod:    cmp     #'Q'
        bne     !+
        jmp     logoff
!:      cmp     #'X'
        bne     !+
        lda     saved
        beq     !+
        jsr     creds_forget
        ldx     #0
fg:     lda     t_forgot,x
        sta     errbuf,x
        beq     fgd
        inx
        bne     fg
fgd:    lda     #1
        sta     err_shown
        jmp     again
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

t_forgot: .text "Saved login forgotten."
        .byte   0

// attend une touche pendant A unités d'horloge ; A = touche, 0 si aucune
wait_key_t: {
        sta     wq_lim
        :tstart(t_wq)
l:      jsr     anim
        jsr     GETIN
        cmp     #0
        bne     e
        jsr     clock
        sec
        sbc     t_wq
        cmp     wq_lim
        bcc     l
        lda     #0
e:      rts
}

// « Logging in as … » pendant 2 s. C = 1 : on continue (connexion automatique) ; C = 0 : une touche, accueil.
auto_prompt: {
        :ink(BLACK)
        lda     #11
        ldx     #23
        jsr     clrrows
        :ink(LIGHTBLUE)
        :at(6, 12)
        :print("Logging in as ")
        :ink(YELLOW)
        lda     #<nick
        sta     p0
        lda     #>nick
        sta     p0 + 1
        ldx     #12
        jsr     print_field
        :ink(LIGHTBLUE)
        :print("...")
        :ink(GRAY2)
        :center(15, "press a key to use another account")
        lda     #2 * T_SEC
        jsr     wait_key_t
        cmp     #0
        bne     key
        sec
        rts
key:    clc
        rts
}

// après une connexion par l'accueil : proposer la connexion automatique (identifiants écrits sur la carte)
offer_auto: {
        :ink(BLACK)
        lda     #17
        ldx     #23
        jsr     clrrows
        :ink(WHITE)
        :at(1, 18)
        :print("Log in automatically on this C64?")
        :ink(GRAY2)
        :at(1, 19)
        :print("(the password is kept on the SD card)")
        :ink(WHITE)
        :at(1, 21)
        :print("Y")
        :ink(LIGHTBLUE)
        :print(" yes   ")
        :ink(WHITE)
        :print("N")
        :ink(LIGHTBLUE)
        :print(" no")
l:      jsr     idle_key
        cmp     #0
        beq     r
        jsr     upkey
        cmp     #'Y'
        beq     yes
        cmp     #'N'
        bne     l
r:      rts
yes:    :note("Saving...")
        jsr     creds_save
        bcc     fail
        lda     #1
        sta     saved
        rts
fail:   :note("Cannot write on the SD card.")
        lda     #2 * T_SEC
        jmp     wait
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

        .var menu_keys = List().add("1", "2", "3", "4", "5", "6")
        .var menu_labels = List().add("Forums", "Mail", "Chat", "Downloads", "Who's online", "Log off")
        .var menu_hints = List().add("talk about it", "private notes", "live rooms", "files for you", "who is here", "see you soon")
menu: {
        ldx     #$FF
        txs
        lda     #0                  // connexion rétablie : délai de reconnexion remis à 3 s
        sta     fails
        sta     frz                 // et compte des blocages de l'Ultimate remis à zéro
        lda     #0
        sta     in_chat
        jsr     header              // titre géant en haut, comme l'accueil
        :ink(WHITE)
        jsr     clrscr
        lda     #0
        jsr     draw_logo
        jsr     draw_version
        lda     #4
        jsr     rainbow_line
        :ink(GRAY2)
        :center(24, "the BBS for the C64 Ultimate")
        :ink(WHITE)
        :at(6, 7)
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
        :at(6, 8)
        lda     unread
        bne     !+
        :ink(LIGHTBLUE)
        :print("No new mail.")
        jmp     items
!:      :ink(YELLOW)
        lda     unread
        jsr     print_byte
        :print(" new mail")
items:  :ink(WHITE)
        .for (var i = 0; i < 6; i++) {
        :at(6, 11 + i * 2)
        :print(menu_keys.get(i))
        }
        :ink(LIGHTBLUE)
        .for (var i = 0; i < 6; i++) {
        :at(9, 11 + i * 2)
        :print(menu_labels.get(i))
        }
        :ink(GRAY2)
        .for (var i = 0; i < 6; i++) {
        :at(23, 11 + i * 2)
        :print(menu_hints.get(i))
        }
        lda     #23
        jsr     rainbow_line
keys:   jsr     idle_key
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      jsr     upkey               // F7 ne déconnecte pas (touche « retour » partout ailleurs)
        cmp     #'1'                // chiffres 1-6 = F M C D W Q
        bcc     nod
        cmp     #'7'
        bcs     nod
        sbc     #'1' - 1            // (C = 0 : on retire '1')
        tax
        lda     menu_map,x
nod:    cmp     #'Q'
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
        jsr     header
        :ink(WHITE)
        :at(1, 3)
        :print("Who's online")
        :ink(GRAY3)
        :at(1, 23)
        :print("Press any key.")
// liste redemandée toutes les WHO_SEC s tant qu'aucune touche n'est tapée ; chaque ligne est effacée juste
// avant d'être réécrite (pas de clignotement), puis les lignes restantes sous la liste
again:  jsr     sync
        bcs     lj9
        jmp     lost
lj9:
        jsr     tx_reset
        :tx("WHO")
        jsr     send_tx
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
        tax
        jsr     clrrows
        lda     #3
        sta     cx
        ldx     #1
        jsr     field
        jsr     nick_color
        sta     color
        ldx     #12
        jsr     print_field
        lda     #18
        sta     cx
        :ink(GRAY3)
        ldx     #20
        jsr     print_field
        inc     who_row
        jmp     l
end:    lda     who_row
        cmp     #22
        bcs     wait
        ldx     #21
        jsr     clrrows
wait:   jsr     idle_key_timed
        bcs     again               // délai écoulé : nouvelle liste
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
        lda     #NOTE_CHAT
        jsr     rainbow_line
        :ink(GRAY2)
        :at(1, NOTE_CHAT)
        :print(" F1 next room  F7 back ")
        lda     #NOTE_CHAT
        sta     note_row
        :ink(BLACK)                 // lignes 23-24 : saisie (sans le filet du bas)
        lda     #23
        ldx     #24
        jsr     clrrows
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
user:   jsr     nick_color
        sta     color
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

// A = couleur du pseudo en p0 (jusqu'à '|' ou 0) : jaune pour soi, sinon toujours la même couleur pour un même
// pseudo (somme de ses lettres). Ne change pas p0.
nick_color: {
        lda     #0
        sta     nc_sum
        lda     #1
        sta     nc_me
        ldy     #0
l:      lda     (p0),y
        beq     e
        cmp     #'|'
        beq     e
        cmp     nick,y
        beq     !+
        lda     #0
        sta     nc_me
        lda     (p0),y
!:      clc
        adc     nc_sum
        sta     nc_sum
        iny
        cpy     #12
        bne     l
e:      lda     nick,y              // même longueur que son propre pseudo ?
        beq     !+
        lda     #0
        sta     nc_me
!:      lda     nc_me
        beq     other
        lda     #YELLOW
        rts
other:  lda     nc_sum
        and     #7
        tax
        lda     nick_pal,x
        rts
}
nick_pal: .byte CYAN, LIGHTGREEN, LIGHTRED, ORANGE, LIGHTBLUE, 4, GREEN, GRAY3
nc_sum: .byte 0
nc_me:  .byte 0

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
fails:   .byte 0
frz:     .byte 0                 // blocages de l'Ultimate depuis le dernier passage au menu
t_frz:   .word 0
backoff: .byte 3 * T_SEC, 10 * T_SEC
auto_try: .byte 0
login_map: .text "LRQX"
menu_map: .text "FMCDWQ"
logo_on: .byte 0
logo_row: .byte 0
anim_t:  .byte 0
anim_ph: .byte 0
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
t_ikt:   .word 0
nick:    .fill 13, 0
pass:    .fill 17, 0
errbuf:  .fill 40, 0
