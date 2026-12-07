// Forums et courrier : listes à curseur, visionneuse de texte, éditeur de message (docs/protocole.md).
//
// Mémoire (ROM BASIC coupée, $01 = $36) :
//   DOC..DOC_END        texte de la visionneuse (lignes finies par 0)
//   $A000-$AF9F         éditeur : 100 lignes de 40 octets
//   $B000/$B200/$B400   visionneuse : adresse basse, haute et couleur de chaque ligne (DOC_MAX lignes)

        .const DOC = $5000
        .const DOC_END = $A000
        .const DOC_LO = $B000
        .const DOC_HI = $B200
        .const DOC_COL = $B400
        .const DOC_MAX = 500
        .const EDBUF = $A000
        .const TE_MAX = 100             // lignes par message (limite du serveur)
        .const TE_W = 38                // caractères par ligne (limite du serveur)
        .const TE_TOP = 5
        .const TE_ROWS = 17
        .const VIEW_TOP = 2
        .const VIEW_ROWS = 21
        .const LIST_TOP = 3
        .const LIST_MAX = 9             // listes numérotées 1-9 (le serveur envoie 9 éléments par page)

        .const K_DOWN = $11
        .const K_UP = $91
        .const K_RIGHT = $1D
        .const K_LEFT = $9D
        .const K_SPACE = $20

// ---------------------------------------------------------------- petits outils

// texte p0 (jusqu'à 0 ou '|') recopié en p1, Y caractères au plus (fini par 0) ; p0 avance après le séparateur
copy_field: {
        sty     cf_max
        ldy     #0
l:      lda     (p0),y
        beq     e
        cmp     #'|'
        beq     e
        cpy     cf_max
        bcs     sk
        sta     (p1),y
sk:     iny
        bne     l
e:      tya                         // p0 += Y (+1 si séparateur)
        pha
        cpy     cf_max
        bcc     !+
        ldy     cf_max
!:      lda     #0
        sta     (p1),y
        pla
        tay
        lda     (p0),y
        beq     !+
        iny
!:      tya
        clc
        adc     p0
        sta     p0
        bcc     !+
        inc     p0 + 1
!:      rts
}
cf_max: .byte 0

// A = octet ajouté à txbuf en décimal
tx_byte: {
        ldx     #0
        stx     tb_any
        ldy     #100
        jsr     dg
        ldy     #10
        jsr     dg
        ora     #'0'
        jmp     tx_char
dg:     sty     tb_div
        ldx     #0
l:      cmp     tb_div
        bcc     d
        sbc     tb_div
        inx
        bne     l
d:      pha
        txa
        bne     sh
        lda     tb_any
        beq     sk
sh:     txa
        ora     #'0'
        jsr     tx_char
        lda     #1
        sta     tb_any
sk:     pla
        rts
}
tb_any: .byte 0
tb_div: .byte 0

// END|page|pages -> cur_page, cur_pages
read_end: {
        ldx     #1
        jsr     field
        jsr     parse_num
        lda     num
        sta     cur_page
        ldx     #2
        jsr     field
        jsr     parse_num
        lda     num
        sta     cur_pages
        rts
}

// « page x/y » en bas à droite (ligne 23)
show_page: {
        :ink(GRAY1)
        :at(29, 23)
        :print("page ")
        lda     cur_page
        jsr     print_byte
        lda     #'/'
        jsr     putc
        lda     cur_pages
        jmp     print_byte
}

// ligne d'aide en bas (texte qui suit le JSR), gris
        .macro help(t) {
        :ink(GRAY2)
        :at(1, 24)
        :print(t)
        }

// C = 1 si `line` est END|... ; C = 0 sinon (A = 1er caractère)
is_end: {
        lda     line
        cmp     #'E'
        bne     no
        lda     line + 1
        cmp     #'N'
        bne     no
        sec
        rts
no:     lda     line
        clc
        rts
}

// ERR|code|message : message dans la ligne de notification
show_err: {
        ldx     #2
        jsr     field
        jmp     show_note
}

// ---------------------------------------------------------------- liste à curseur (2 lignes par élément)

// inverse la ligne A de l'écran ; toute la ligne prend la couleur du titre (colonne 2) : barre d'une seule couleur
invert_row: {
        sta     cy
        lda     #0
        sta     cx
        jsr     setpos
        ldy     #2
        lda     (clr),y
        sta     ir_col
        ldy     #39
l:      lda     (scr),y
        eor     #$80
        sta     (scr),y
        lda     ir_col
        sta     (clr),y
        dey
        bpl     l
        rts
}
ir_col: .byte 0

sel_row: {
        lda     sel
        asl
        clc
        adc     #LIST_TOP
        rts
}

// numéro de l'élément nitems (1-9) en colonne 0 de la ligne cy, en blanc
item_num: {
        lda     #0
        sta     cx
        :ink(WHITE)
        lda     nitems
        clc
        adc     #'1'
        jmp     putc
}

// p1 = case de l'identifiant de l'élément X (6 octets)
item_ptr: {
        lda     it_lo,x
        sta     p1
        lda     it_hi,x
        sta     p1 + 1
        rts
}

// identifiant (champ 1 de `line`) gardé pour l'élément nitems
keep_id: {
        ldx     nitems
        jsr     item_ptr
        ldx     #1
        jsr     field
        ldy     #5
        jmp     copy_field
}

// ajoute l'identifiant de l'élément choisi à txbuf
tx_sel_id: {
        ldx     sel
        lda     it_lo,x
        sta     p0
        lda     it_hi,x
        sta     p0 + 1
        jmp     tx_str
}

// Choix dans la liste (nitems éléments, déjà affichés). Haut/bas déplacent la barre ; toute autre touche est
// rendue dans A (0 = connexion perdue). sel = élément choisi.
list_select: {
        lda     sel
        cmp     nitems
        bcc     !+
        lda     #0
        sta     sel
!:      lda     nitems
        beq     l
        jsr     sel_row
        jsr     invert_row
l:      jsr     idle_key
        cmp     #0
        beq     e
        cmp     #K_DOWN
        beq     down
        cmp     #K_UP
        beq     up
        cmp     #'1'                // chiffre : choisit l'élément et l'ouvre (rendu comme RETURN)
        bcc     e
        cmp     #'9' + 1
        bcs     e
        sbc     #'1' - 1            // (C = 0 : on retire '1')
        cmp     nitems
        bcs     l
        pha
        jsr     move
        pla
        sta     sel
        jsr     sel_row
        jsr     invert_row
        lda     #K_RETURN
e:      rts
down:   ldx     sel
        inx
        cpx     nitems
        bcs     l
        jsr     move
        inc     sel
        jmp     show
up:     lda     sel
        beq     l
        jsr     move
        dec     sel
show:   jsr     sel_row
        jsr     invert_row
        jmp     l
move:   jsr     sel_row             // efface la barre
        jmp     invert_row
}

// ---------------------------------------------------------------- visionneuse

doc_reset: {
        lda     #0
        sta     dn
        sta     dn + 1
        sta     top
        sta     top + 1
        lda     #<DOC
        sta     dptr
        lda     #>DOC
        sta     dptr + 1
        rts
}

// dp = DOC_LO + dn
dn_ptr: {
        lda     dn
        clc
        adc     #<DOC_LO
        sta     dp
        lda     dn + 1
        adc     #>DOC_LO
        sta     dp + 1
        rts
}

// ajoute la ligne p0 (jusqu'à 0 ou '|', 40 caractères au plus), couleur A ; p0 avance après le séparateur
doc_add: {
        sta     da_col
        lda     dn + 1              // plein ?
        cmp     #>DOC_MAX
        bcc     ok
        lda     dn
        cmp     #<DOC_MAX
        bcc     ok
        rts
ok:     lda     dptr + 1
        cmp     #>(DOC_END - 64)
        bcc     !+
        rts
!:      jsr     dn_ptr
        ldy     #0
        lda     dptr
        sta     (dp),y
        lda     dp + 1
        clc
        adc     #>(DOC_HI - DOC_LO)
        sta     dp + 1
        lda     dptr + 1
        sta     (dp),y
        lda     dp + 1
        clc
        adc     #>(DOC_COL - DOC_HI)
        sta     dp + 1
        lda     da_col
        sta     (dp),y
        lda     dptr
        sta     p1
        lda     dptr + 1
        sta     p1 + 1
        ldy     #40
        jsr     copy_field
        ldy     #0                  // dptr += longueur + 1
!:      lda     (p1),y
        beq     !+
        iny
        bne     !-
!:      iny
        tya
        clc
        adc     dptr
        sta     dptr
        bcc     !+
        inc     dptr + 1
!:      inc     dn
        bne     !+
        inc     dn + 1
!:      rts
}
da_col: .byte 0

// ajoute la ligne composée dans dl_tmp
doc_add_tmp: {
        pha
        lda     #<dl_tmp
        sta     p0
        lda     #>dl_tmp
        sta     p0 + 1
        pla
        jmp     doc_add
}

// dl_tmp : construction d'une ligne (dt_n caractères)
dt_reset: {
        lda     #0
        sta     dt_n
        sta     dl_tmp
        rts
}
// ajoute le champ p0 (jusqu'à 0 ou '|') à dl_tmp ; p0 avance
dt_field: {
l:      ldy     #0
        lda     (p0),y
        beq     e
        inc     p0
        bne     !+
        inc     p0 + 1
!:      cmp     #'|'
        beq     e
        jsr     dt_char
        jmp     l
e:      rts
}
dt_char: {
        ldx     dt_n
        cpx     #40
        bcs     e
        sta     dl_tmp,x
        inx
        stx     dt_n
        lda     #0
        sta     dl_tmp,x
e:      rts
}
        .macro dt_text(t) {
        ldx     #0
l:      lda     s,x
        beq     o
        stx     xsave
        jsr     dt_char
        ldx     xsave
        inx
        bne     l
s:      .text   t
        .byte   0
o:
        }

// ligne vide dans le document
doc_blank: {
        jsr     dt_reset
        lda     #WHITE
        jmp     doc_add_tmp
}

// dessine les lignes top.. du document dans la zone VIEW_TOP..
view_draw: {
        lda     #0
        sta     vr
l:      lda     vr
        clc
        adc     #VIEW_TOP
        sta     cy
        tax
        :ink(WHITE)
        lda     cy
        jsr     clrrows
        lda     top                 // ligne = top + vr
        clc
        adc     vr
        sta     vl
        lda     top + 1
        adc     #0
        sta     vl + 1
        cmp     dn + 1
        bcc     show
        bne     next
        lda     vl
        cmp     dn
        bcs     next
show:   lda     vl
        clc
        adc     #<DOC_LO
        sta     dp
        lda     vl + 1
        adc     #>DOC_LO
        sta     dp + 1
        ldy     #0
        lda     (dp),y
        sta     p0
        lda     dp + 1
        clc
        adc     #>(DOC_HI - DOC_LO)
        sta     dp + 1
        lda     (dp),y
        sta     p0 + 1
        lda     dp + 1
        clc
        adc     #>(DOC_COL - DOC_HI)
        sta     dp + 1
        lda     (dp),y
        sta     color
        lda     #1
        sta     cx
        ldx     #39
        jsr     print_field
next:   inc     vr
        lda     vr
        cmp     #VIEW_ROWS
        bne     l
        rts
}

// maxt = dn - VIEW_ROWS (0 si négatif)
max_top: {
        lda     dn
        sec
        sbc     #VIEW_ROWS
        sta     maxt
        lda     dn + 1
        sbc     #0
        sta     maxt + 1
        bcs     !+
        lda     #0
        sta     maxt
        sta     maxt + 1
!:      rts
}

// top = min(top, maxt)
clamp_top: {
        jsr     max_top
        lda     top + 1
        cmp     maxt + 1
        bcc     e
        bne     set
        lda     top
        cmp     maxt
        bcc     e
set:    lda     maxt
        sta     top
        lda     maxt + 1
        sta     top + 1
e:      rts
}

// Affiche le document et gère le défilement (haut/bas, ESPACE = page). Autres touches rendues dans A (0 = perdu).
view_doc: {
        jsr     view_draw
l:      jsr     idle_key
        cmp     #0
        beq     e
        cmp     #K_DOWN
        beq     down
        cmp     #K_UP
        beq     up
        cmp     #K_SPACE
        beq     page
e:      rts
down:   lda     top
        clc
        adc     #1
        sta     top
        bcc     redraw
        inc     top + 1
        jmp     redraw
up:     lda     top
        ora     top + 1
        beq     l
        lda     top
        bne     !+
        dec     top + 1
!:      dec     top
        jmp     redraw
page:   lda     top
        clc
        adc     #VIEW_ROWS - 1
        sta     top
        bcc     redraw
        inc     top + 1
redraw: jsr     clamp_top
        jsr     view_draw
        jmp     l
}

// ---------------------------------------------------------------- éditeur de message (« machine à écrire »)
// On tape à la fin du texte ; RETURN = nouvelle ligne ; DEL efface (et remonte d'une ligne) ; coupure automatique
// aux mots à 38 caractères. F1 = envoyer, F7/STOP = abandonner (confirmation).

// p1 = ligne X de l'éditeur
te_ptr: {
        lda     te_lo,x
        sta     p1
        lda     te_hi,x
        sta     p1 + 1
        rts
}

te_init: {
        lda     #1
        sta     te_n
        lda     #0
        sta     te_len
        sta     EDBUF
        rts
}

// première ligne visible
te_first: {
        lda     te_n
        sec
        sbc     #TE_ROWS
        bcs     !+
        lda     #0
!:      rts
}

// redessine toutes les lignes visibles et le curseur
te_draw_all: {
        jsr     te_first
        sta     tf
        lda     #0
        sta     tr
l:      lda     tr
        clc
        adc     #TE_TOP
        tax
        :ink(WHITE)
        txa
        jsr     clrrows
        lda     tf
        clc
        adc     tr
        cmp     te_n
        bcs     next
        tax
        jsr     te_ptr
        lda     p1
        sta     p0
        lda     p1 + 1
        sta     p0 + 1
        lda     #1
        sta     cx
        ldx     #TE_W
        jsr     print_field
next:   inc     tr
        lda     tr
        cmp     #TE_ROWS
        bne     l
        jmp     te_cursor
}

// redessine la ligne courante et le curseur
te_draw_cur: {
        jsr     te_row
        tax
        :ink(WHITE)
        txa
        jsr     clrrows
        ldx     te_n
        dex
        jsr     te_ptr
        lda     p1
        sta     p0
        lda     p1 + 1
        sta     p0 + 1
        lda     #1
        sta     cx
        ldx     #TE_W
        jsr     print_field
        jmp     te_cursor
}

// A = ligne d'écran de la ligne courante
te_row: {
        jsr     te_first
        sta     tf
        lda     te_n
        sec
        sbc     #1
        sec
        sbc     tf
        clc
        adc     #TE_TOP
        rts
}

te_cursor: {
        jsr     te_row
        sta     cy
        lda     te_len
        clc
        adc     #1
        sta     cx
        lda     #$80
        sta     rvs
        lda     #' '
        jsr     putc
        lda     #0
        sta     rvs
        rts
}

// Saisie du texte. A = K_F1 (envoyer) ou K_F7 (abandon confirmé) ; A = 0 si la connexion est perdue.
te_edit: {
        :help("F1 send   F7 cancel   RETURN new line")
        jsr     te_draw_all
l:      jsr     idle_key
        cmp     #0
        bne     !+
        rts
!:      cmp     #K_F1
        bne     !+
        rts
!:      cmp     #K_F7
        beq     cancel
        cmp     #K_STOP
        beq     cancel
        cmp     #K_RETURN
        beq     newl
        cmp     #K_DEL
        beq     del
        jsr     pet2asc
        bcs     l
        jsr     te_char
        jmp     l
newl:   lda     te_n
        cmp     #TE_MAX
        bcs     l
        tax
        jsr     te_ptr
        lda     #0
        tay
        sta     (p1),y
        sta     te_len
        inc     te_n
        jsr     te_draw_all
        jmp     l
del:    lda     te_len
        beq     join
        dec     te_len
        ldx     te_n
        dex
        jsr     te_ptr
        ldy     te_len
        lda     #0
        sta     (p1),y
        jsr     te_draw_cur
        jmp     l
join:   lda     te_n                // ligne vide : on la retire, retour à la fin de la précédente
        cmp     #2
        bcc     l
        dec     te_n
        ldx     te_n
        dex
        jsr     te_ptr
        ldy     #0
!:      lda     (p1),y
        beq     !+
        iny
        bne     !-
!:      sty     te_len
        jsr     te_draw_all
        jmp     l
cancel: :note("Discard this message? (Y/N)")
!:      jsr     idle_key
        cmp     #0
        bne     !+
        rts
!:      jsr     upkey
        cmp     #'Y'
        beq     yes
        :ink(BLACK)
        lda     #NOTE_MENU
        tax
        jsr     clrrows
        :help("F1 send   F7 cancel   RETURN new line")
        jmp     l
yes:    lda     #K_F7
        rts
}

// A = caractère ASCII ajouté à la fin du texte (coupure aux mots en fin de ligne)
te_char: {
        sta     tc
        lda     te_len
        cmp     #TE_W
        bcs     wrap
        ldx     te_n
        dex
        jsr     te_ptr
        ldy     te_len
        lda     tc
        sta     (p1),y
        iny
        lda     #0
        sta     (p1),y
        inc     te_len
        jmp     te_draw_cur
wrap:   lda     te_n
        cmp     #TE_MAX
        bcc     !+
        rts
!:      ldx     te_n                // p0 = nouvelle ligne
        jsr     te_ptr
        lda     p1
        sta     p0
        lda     p1 + 1
        sta     p0 + 1
        ldx     te_n                // p1 = ligne courante
        dex
        jsr     te_ptr
        ldy     #TE_W - 1           // dernier espace de la ligne courante
!:      lda     (p1),y
        cmp     #' '
        beq     sp
        dey
        bne     !-
        ldy     #0                  // pas d'espace : le mot continue sur la ligne suivante
        jmp     put
sp:     sty     tk                  // fin du mot déplacée sur la nouvelle ligne
        lda     #0
        sta     (p1),y
        iny
        ldx     #0
mv:     cpy     #TE_W
        bcs     mvd
        lda     (p1),y
        sty     ysave
        stx     xsave
        ldy     xsave
        sta     (p0),y
        ldy     ysave
        iny
        inx
        jmp     mv
mvd:    txa
        tay
put:    lda     tc
        sta     (p0),y
        iny
        lda     #0
        sta     (p0),y
        sty     te_len
        inc     te_n
        jmp     te_draw_all
}

// envoie les lignes B du texte puis END. C = 0 si la connexion est perdue.
te_send: {
        lda     #0
        sta     ts_i
l:      jsr     tx_reset
        :tx("B|")
        ldx     ts_i
        jsr     te_ptr
        lda     p1
        sta     p0
        lda     p1 + 1
        sta     p0 + 1
        jsr     tx_str
        jsr     send_tx
        bcc     e
        inc     ts_i
        lda     ts_i
        cmp     te_n
        bne     l
        jsr     tx_reset
        :tx("END")
        jmp     send_tx
e:      rts
}

// En-tête d'écran d'écriture : titre (texte après le JSR) en ligne 3, filets, éditeur vide
        .macro compose_screen(t) {
        jsr     header
        :ink(WHITE)
        :at(1, 2)
        :print(t)
        :ink(GRAY1)
        lda     #22
        ldx     #$40
        jsr     hline
        jsr     te_init
        }

// Saisie sur une ligne : étiquette déjà affichée, champ en (A = colonne, X = ligne), Y = longueur max.
// A = RETURN ou STOP, 0 si perdu. Le texte est dans ebuf.
ask_field: {
        sta     ed_col
        stx     ed_row
        sty     ed_max
        lda     #0
        sta     ed_mask
        :help("RETURN next   STOP cancel")   // plus court que l'aide de te_edit, qui la recouvre
        :ink(YELLOW)
        jmp     input_field
}

// Texte tapé puis envoi de l'en-tête (déjà dans txbuf, sans LF) + corps, attente de la réponse.
// A = 1 : accepté (line = OK...) ; 2 : abandon ou refus (message affiché) ; 0 : connexion perdue.
compose_send: {
        lda     txn                 // l'en-tête est gardé pendant la saisie
        sta     cs_n
        ldx     #0
!:      lda     txbuf,x
        sta     cs_hdr,x
        inx
        cpx     cs_n
        bne     !-
        jsr     te_edit
        cmp     #0
        beq     lost
        cmp     #K_F7
        beq     abort
        lda     te_n                // texte vide ?
        cmp     #1
        bne     go
        lda     te_len
        beq     abort
go:     jsr     sync
        bcc     lost
        ldx     #0
!:      lda     cs_hdr,x
        sta     txbuf,x
        inx
        cpx     cs_n
        bne     !-
        stx     txn
        jsr     send_tx
        bcc     lost
        :note("Sending...")
        jsr     te_send
        bcc     lost
        jsr     wait_reply
        bcc     lost
        lda     line
        cmp     #'O'
        bne     refused
        lda     #1
        rts
refused: jsr    show_err
abort:  lda     #2
        rts
lost:   lda     #0
        rts
}

// ---------------------------------------------------------------- forums

forums: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("FORUMS")
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        :print("forums")
        lda     #0
        sta     nitems
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end              // seule END termine la liste ; une ligne inattendue est ignorée
        bcs     done
        cmp     #'F'
        bne     l
        lda     nitems
        cmp     #LIST_MAX
        bcs     l
        jsr     keep_id
        ldx     nitems              // nom du forum en p1 (pour l'en-tête des sujets)
        lda     fn_lo,x
        sta     p1
        lda     fn_hi,x
        sta     p1 + 1
        ldx     #4
        jsr     field
        ldy     #20
        jsr     copy_field
        lda     nitems
        asl
        clc
        adc     #LIST_TOP
        sta     cy
        jsr     item_num
        lda     #2
        sta     cx
        :ink(LIGHTBLUE)
        ldx     #4
        jsr     field
        ldx     #30
        jsr     print_field
        inc     cy
        lda     #4
        sta     cx
        :ink(GRAY2)
        ldx     #2
        jsr     field
        ldx     #5
        jsr     print_field
        :print(" topics, last post ")
        ldx     #3
        jsr     field
        ldx     #10
        jsr     print_field
        inc     nitems
        jmp     l
done:   :help("1-9 open   F7 back")
keys:   jsr     list_select
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        beq     open
        cmp     #K_F7
        beq     back
        cmp     #K_STOP
        bne     keys
back:   jmp     menu
open:   lda     nitems
        beq     keys
        lda     sel                 // forum choisi : identifiant et nom gardés
        sta     cur_forum
        ldx     sel
        jsr     item_ptr
        ldy     #0
!:      lda     (p1),y
        sta     forum_id,y
        iny
        cpy     #6
        bne     !-
        lda     #0
        sta     sel
        lda     #1
        sta     cur_page
        jmp     topics
}

// nom du forum choisi en p0
forum_name: {
        ldx     cur_forum
        lda     fn_lo,x
        sta     p0
        lda     fn_hi,x
        sta     p0 + 1
        rts
}

// sujets du forum forum_id, page cur_page
topics: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("TOPICS|")
        :txbuf_(forum_id)
        :tx("|")
        lda     cur_page
        jsr     tx_byte
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        jsr     forum_name
        ldx     #20
        jsr     print_field
        lda     #0
        sta     nitems
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end
        bcc     lb0_1046
        jmp     done
lb0_1046:
        cmp     #'T'
        bne     other
        lda     nitems
        cmp     #LIST_MAX
        bcs     l
        jsr     keep_id
        lda     nitems
        asl
        clc
        adc     #LIST_TOP
        sta     cy
        jsr     item_num
        lda     #2
        sta     cx
        :ink(LIGHTBLUE)
        ldx     #5
        jsr     field
        ldx     #30
        jsr     print_field
        inc     cy
        lda     #4
        sta     cx
        :ink(CYAN)
        ldx     #3
        jsr     field
        ldx     #12
        jsr     print_field
        :ink(GRAY2)
        lda     #' '
        jsr     putc
        ldx     #4
        jsr     field
        ldx     #10
        jsr     print_field
        lda     #' '
        jsr     putc
        ldx     #2
        jsr     field
        ldx     #4
        jsr     print_field
        :print(" replies")
        inc     nitems
        jmp     l
other:  lda     line + 1            // ERR|... ; toute autre ligne inattendue est ignorée
        cmp     #'R'
        beq     err
        jmp     l
err:    jsr     show_err
        jmp     forums
done:   jsr     read_end
        jsr     show_page
        lda     nitems
        bne     !+
        :ink(GRAY3)
        :at(2, 5)
        :print("No topics yet: press N to start one.")
!:      :help("1-9 read  N new  <> page  F7 back")
keys:   jsr     list_select
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        beq     open
        cmp     #K_RIGHT
        beq     next
        cmp     #K_LEFT
        beq     prev
        cmp     #K_F7
        beq     back
        cmp     #K_STOP
        beq     back
        jsr     upkey
        cmp     #'N'
        bne     keys
        jmp     new_topic
back:   lda     cur_forum
        sta     sel
        jmp     forums
next:   lda     cur_page
        cmp     cur_pages
        bcs     keys
        inc     cur_page
        lda     #0
        sta     sel
        jmp     topics
prev:   lda     cur_page
        cmp     #2
        bcc     keys
        dec     cur_page
        lda     #0
        sta     sel
        jmp     topics
open:   lda     nitems
        beq     keys
        ldx     sel                 // sujet choisi
        jsr     item_ptr
        ldy     #0
!:      lda     (p1),y
        sta     topic_id,y
        iny
        cpy     #6
        bne     !-
        lda     cur_page
        sta     topics_page
        lda     sel
        sta     topics_sel
        lda     #1
        sta     read_page
        jmp     read_topic
}

// retour à la liste des sujets, à la page et sur l'élément quittés
back_to_topics: {
        lda     topics_page
        sta     cur_page
        lda     topics_sel
        sta     sel
        jmp     topics
}

// messages du sujet topic_id, page read_page (0 = dernière)
read_topic: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("READ|")
        :txbuf_(topic_id)
        :tx("|")
        lda     read_page
        jsr     tx_byte
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        jsr     forum_name
        ldx     #20
        jsr     print_field
        jsr     doc_reset
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end
        bcs     done
        cmp     #'T'
        beq     title
        cmp     #'P'
        beq     post
        cmp     #'B'
        beq     body
        cmp     #'E'
        bne     l
        jsr     show_err            // ERR
        jmp     back_to_topics
title:  ldx     #5
        jsr     field
        lda     #YELLOW
        jsr     doc_add
        jmp     l
post:   jsr     doc_blank
        jsr     dt_reset
        ldx     #2
        jsr     field
        jsr     dt_field
        :dt_text("  ")
        ldx     #3
        jsr     field
        jsr     dt_field
        lda     #CYAN
        jsr     doc_add_tmp
        jmp     l
body:   ldx     #1
        jsr     field
        lda     #WHITE
        jsr     doc_add
        jmp     l
done:   jsr     read_end
        lda     cur_page
        sta     read_page
        jsr     show_page
        :help("CRSR scroll  SPC page  <> more  R reply")
keys:   jsr     view_doc
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_F7
        beq     back
        cmp     #K_STOP
        beq     back
        cmp     #K_RIGHT
        beq     next
        cmp     #K_LEFT
        beq     prev
        jsr     upkey
        cmp     #'R'
        bne     keys
        jmp     reply
back:   jmp     back_to_topics
next:   lda     read_page
        cmp     cur_pages
        bcs     keys
        inc     read_page
        jmp     read_topic
prev:   lda     read_page
        cmp     #2
        bcc     keys
        dec     read_page
        jmp     read_topic
reply:  :compose_screen("Reply")
        jsr     tx_reset
        :tx("REPLY|")
        :txbuf_(topic_id)
        jsr     compose_send
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #1
        beq     !+
        jmp     read_topic          // abandon ou refus : on revient au sujet
!:      lda     #0                  // envoyé : dernière page, où se trouve la réponse
        sta     read_page
        jmp     read_topic
}

new_topic: {
        :compose_screen("New topic in ")
        :ink(WHITE)
        :at(14, 2)
        jsr     forum_name
        ldx     #20
        jsr     print_field
        :ink(WHITE)
        :at(1, 3)
        :print("Title:")
        lda     #8
        ldx     #3
        ldy     #30
        jsr     ask_field
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        bne     cancel
        lda     elen
        beq     cancel
        :ink(GRAY3)                 // titre figé (sans curseur)
        lda     #8
        sta     cx
        lda     #3
        sta     cy
        lda     #<ebuf
        sta     p0
        lda     #>ebuf
        sta     p0 + 1
        ldx     #31
        jsr     print_field
        lda     #' '                // efface le curseur
        jsr     putc
        jsr     tx_reset
        :tx("POST|")
        :txbuf_(forum_id)
        :tx("|")
        :txbuf_(ebuf)
        jsr     compose_send
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #1
        bne     cancel
        ldx     #1                  // OK|id : on ouvre le nouveau sujet
        jsr     field
        lda     #<topic_id
        sta     p1
        lda     #>topic_id
        sta     p1 + 1
        ldy     #5
        jsr     copy_field
        lda     #1
        sta     read_page
        sta     topics_page
        lda     #0
        sta     topics_sel
        jmp     read_topic
cancel: jmp     back_to_topics
}

// ---------------------------------------------------------------- courrier

mail: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("MAIL|")
        lda     cur_page
        jsr     tx_byte
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        :print("mail")
        lda     #0
        sta     nitems
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end
        bcc     lb0_1320
        jmp     done
lb0_1320:
        cmp     #'M'
        bne     l
        lda     nitems
        cmp     #LIST_MAX
        bcs     l
        jsr     keep_id
        lda     nitems
        asl
        clc
        adc     #LIST_TOP
        sta     cy
        jsr     item_num
        ldx     #2                  // non lu : étoile jaune
        jsr     field
        ldy     #0
        lda     (p0),y
        ldx     nitems
        sta     it_read,x
        cmp     #'0'
        bne     !+
        lda     #1
        sta     cx
        :ink(YELLOW)
        lda     #'*'
        jsr     putc
!:      lda     #3
        sta     cx
        :ink(LIGHTBLUE)
        ldx     #5
        jsr     field
        ldx     #30
        jsr     print_field
        inc     cy
        lda     #5
        sta     cx
        :ink(GRAY2)
        :print("from ")
        :ink(CYAN)
        ldx     #3
        jsr     field
        ldx     #12
        jsr     print_field
        :ink(GRAY2)
        lda     #' '
        jsr     putc
        ldx     #4
        jsr     field
        ldx     #16
        jsr     print_field
        inc     nitems
        jmp     l
done:   jsr     read_end
        jsr     show_page
        lda     nitems
        bne     !+
        :ink(GRAY3)
        :at(2, 5)
        :print("No mail. Press S to write one.")
!:      :help("1-9 read  S send  D delete  F7 back")
keys:   jsr     list_select
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        beq     open
        cmp     #K_RIGHT
        beq     next
        cmp     #K_LEFT
        beq     prev
        cmp     #K_F7
        beq     back
        cmp     #K_STOP
        beq     back
        jsr     upkey
        cmp     #'S'
        bne     !+
        jmp     mail_new
!:      cmp     #'D'
        bne     keys
        lda     nitems
        beq     keys
        ldx     sel
        lda     it_read,x           // effacé sans être lu : un non lu de moins
        sta     del_flag
        jsr     item_ptr
        ldy     #0
!:      lda     (p1),y
        sta     mail_id,y
        iny
        cpy     #6
        bne     !-
        jmp     mail_delete
back:   jmp     menu
next:   lda     cur_page
        cmp     cur_pages
        bcs     keys
        inc     cur_page
        lda     #0
        sta     sel
        jmp     mail
prev:   lda     cur_page
        cmp     #2
        bcc     keys
        dec     cur_page
        lda     #0
        sta     sel
        jmp     mail
open:   lda     nitems
        beq     keys
        ldx     sel
        jsr     item_ptr
        ldy     #0
!:      lda     (p1),y
        sta     mail_id,y
        iny
        cpy     #6
        bne     !-
        jmp     mail_read
}

// demande confirmation puis efface mail_id ; retour à la liste
mail_delete: {
        :note("Delete this mail? (Y/N)")
        jsr     idle_key
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      jsr     upkey
        cmp     #'Y'
        bne     back
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("MDEL|")
        :txbuf_(mail_id)
        jsr     send_tx
        jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      lda     del_flag
        cmp     #'0'
        bne     !+
        lda     unread
        beq     !+
        dec     unread
!:      lda     #0
        sta     sel
back:   jmp     mail
}

mail_read: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("MREAD|")
        :txbuf_(mail_id)
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        :print("mail")
        jsr     doc_reset
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end
        bcc     lb0_1476
        jmp     done
lb0_1476:
        cmp     #'M'
        beq     head
        cmp     #'B'
        bne     lb1_1482
        jmp     body
lb1_1482:
        cmp     #'E'
        bne     l
        jsr     show_err
        jmp     mail
head:   ldx     #2                  // était non lu : un de moins
        jsr     field
        ldy     #0
        lda     (p0),y
        cmp     #'0'
        bne     !+
        lda     unread
        beq     !+
        dec     unread
!:      ldx     #3                  // expéditeur et objet gardés pour la réponse
        jsr     field
        lda     #<mail_from
        sta     p1
        lda     #>mail_from
        sta     p1 + 1
        ldy     #12
        jsr     copy_field
        ldx     #5
        jsr     field
        lda     #<mail_subj
        sta     p1
        lda     #>mail_subj
        sta     p1 + 1
        ldy     #30
        jsr     copy_field
        jsr     dt_reset
        :dt_text("From: ")
        ldx     #3
        jsr     field
        jsr     dt_field
        lda     #CYAN
        jsr     doc_add_tmp
        jsr     dt_reset
        :dt_text("Date: ")
        ldx     #4
        jsr     field
        jsr     dt_field
        lda     #GRAY2
        jsr     doc_add_tmp
        ldx     #5
        jsr     field
        lda     #YELLOW
        jsr     doc_add
        jsr     doc_blank
        jmp     l
body:   ldx     #1
        jsr     field
        lda     #WHITE
        jsr     doc_add
        jmp     l
done:   :ink(GRAY1)
        lda     #23
        ldx     #$40
        jsr     hline
        :help("CRSR scroll  R reply  D delete  F7 back")
keys:   jsr     view_doc
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_F7
        beq     back
        cmp     #K_STOP
        beq     back
        jsr     upkey
        cmp     #'D'
        bne     !+
        lda     #'1'                // déjà lu (compté à l'ouverture)
        sta     del_flag
        jmp     mail_delete
!:      cmp     #'R'
        bne     keys
        jmp     mail_reply
back:   jmp     mail
}

// réponse : destinataire = expéditeur, objet « Re: ... »
mail_reply: {
        lda     #<mail_from
        sta     p0
        lda     #>mail_from
        sta     p0 + 1
        lda     #<mail_to
        sta     p1
        lda     #>mail_to
        sta     p1 + 1
        ldy     #12
        jsr     copy_field
        lda     #<mail_subj
        sta     p0
        lda     #>mail_subj
        sta     p0 + 1
        jsr     dt_reset
        lda     mail_subj           // déjà « Re: » ?
        cmp     #'R'
        bne     add
        lda     mail_subj + 1
        cmp     #'e'
        bne     add
        lda     mail_subj + 2
        cmp     #':'
        beq     keep
add:    :dt_text("Re: ")
keep:   jsr     dt_field
        lda     dl_tmp + 30         // 30 caractères au plus
        lda     #0
        sta     dl_tmp + 30
        jmp     mail_compose
}

// nouveau courrier : destinataire et objet demandés
mail_new: {
        :compose_screen("New mail")
        :ink(WHITE)
        :at(1, 3)
        :print("To:")
        lda     #10
        ldx     #3
        ldy     #12
        jsr     ask_field
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        bne     cancel
        lda     elen
        beq     cancel
        ldx     #12
!:      lda     ebuf,x
        sta     mail_to,x
        dex
        bpl     !-
        :ink(WHITE)
        :at(1, 4)
        :print("Subject:")
        lda     #10
        ldx     #4
        ldy     #30
        jsr     ask_field
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        bne     cancel
        lda     elen
        beq     cancel
        ldx     #30
!:      lda     ebuf,x
        sta     dl_tmp,x
        dex
        bpl     !-
        jmp     mail_send
cancel: jmp     mail
}

// écran d'écriture pour une réponse (mail_to et dl_tmp déjà remplis)
mail_compose: {
        :compose_screen("Reply")
        :ink(WHITE)
        :at(1, 3)
        :print("To:")
        :at(1, 4)
        :print("Subject:")
        jmp     mail_send
}

// affiche destinataire et objet, puis saisie et envoi de SEND|mail_to|dl_tmp
mail_send: {
        :ink(GRAY3)
        :at(10, 3)
        lda     #<mail_to
        sta     p0
        lda     #>mail_to
        sta     p0 + 1
        ldx     #13
        jsr     print_field
        :at(10, 4)
        lda     #<dl_tmp
        sta     p0
        lda     #>dl_tmp
        sta     p0 + 1
        ldx     #31
        jsr     print_field
        jsr     tx_reset
        :tx("SEND|")
        :txbuf_(mail_to)
        :tx("|")
        :txbuf_(dl_tmp)
        jsr     compose_send
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #1
        bne     back
        lda     #0
        sta     sel
back:   jmp     mail
}

// ---------------------------------------------------------------- tables et variables
it_lo:  .fill LIST_MAX, <(item_ids + i * 6)
it_hi:  .fill LIST_MAX, >(item_ids + i * 6)
fn_lo:  .fill LIST_MAX, <(forum_names + i * 21)
fn_hi:  .fill LIST_MAX, >(forum_names + i * 21)
te_lo:  .fill TE_MAX, <(EDBUF + i * 40)
te_hi:  .fill TE_MAX, >(EDBUF + i * 40)
item_ids: .fill LIST_MAX * 6, 0
forum_names: .fill LIST_MAX * 21, 0
nitems: .byte 0
it_read: .fill LIST_MAX, 0
del_flag: .byte 0
sel:    .byte 0
cur_page: .byte 1
cur_pages: .byte 1
cur_forum: .byte 0
topics_page: .byte 1
topics_sel: .byte 0
read_page: .byte 1
forum_id: .fill 6, 0
topic_id: .fill 6, 0
mail_id: .fill 6, 0
mail_from: .fill 13, 0
mail_to: .fill 13, 0
mail_subj: .fill 31, 0
dl_tmp: .fill 41, 0
dt_n:   .byte 0
dn:     .word 0
top:    .word 0
maxt:   .word 0
dptr:   .word 0
vl:     .word 0
vr:     .byte 0
te_n:   .byte 0
te_len: .byte 0
tf:     .byte 0
tr:     .byte 0
tc:     .byte 0
tk:     .byte 0
ts_i:   .byte 0
cs_n:   .byte 0
cs_hdr: .fill 64, 0
