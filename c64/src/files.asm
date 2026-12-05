// Fichiers : liste (FILES), téléchargement (GET) écrit au fil de l'eau sur la carte SD (ou la clé USB) par la
// Command Interface DOS (cible $01, BaseC64/ultimate.md). Dossier : /SD/BBS (créé au besoin), sinon /USB0/BBS, puis /USB1/BBS.

        .const DOS_CD = $11
        .const DOS_MKDIR = $16
        .const DOS_OPEN = $02
        .const DOS_CLOSE = $03
        .const DOS_WRITE = $05
        .const ATTR_WRITE = $0A         // écriture + création (écrase un fichier existant)

// commande DOS : cmd[1..X-1] déjà rempli. C = 1 si accepté. (20 s : une commande DOS peut attendre ~8 s)
dos_exec: {
        lda     #$01
        sta     cmd
        :setlim(20 * T_SEC)
        jmp     uci_exec
}

// cmd[1] = A, puis le texte p0 (fini par 0) à partir de cmd[Y] ; exécute. C = 1 si accepté.
dos_path: {
        sta     cmd + 1
        sty     dp_off
        ldy     #0
l:      lda     (p0),y
        beq     e
        sty     ysave
        pha
        tya
        clc
        adc     dp_off
        tax
        pla
        sta     cmd,x
        ldy     ysave
        iny
        bne     l
e:      tya
        clc
        adc     dp_off
        tax
        jmp     dos_exec
}
dp_off: .byte 0

        .macro dos_cd(s) {
        lda     #<s
        sta     p0
        lda     #>s
        sta     p0 + 1
        lda     #DOS_CD
        ldy     #2
        jsr     dos_path
        }

// Dossier de téléchargement : /SD/BBS, /USB0/BBS (1541 Ultimate-II+) ou /USB1/BBS (créé s'il manque si dl_mk = 1).
// C = 1 si prêt ; dl_root = racine choisie.
dos_folder: {
        lda     #0
        sta     dr_i
r:      ldx     dr_i
        lda     dr_lo,x
        sta     dl_root
        sta     p0
        lda     dr_hi,x
        sta     dl_root + 1
        sta     p0 + 1
        lda     #DOS_CD
        ldy     #2
        jsr     dos_path
        bcs     sub
        lda     uci_bloquee
        bne     ko
        inc     dr_i
        lda     dr_i
        cmp     #3
        bne     r
        beq     ko
sub:    :dos_cd(d_bbs)
        bcs     ok
        lda     uci_bloquee
        bne     ko
        lda     dl_mk               // lecture seule : on ne crée pas le dossier
        beq     ko
        lda     #<d_bbs             // CREATE_DIR BBS, puis on y entre
        sta     p0
        lda     #>d_bbs
        sta     p0 + 1
        lda     #DOS_MKDIR
        ldy     #2
        jsr     dos_path
        :dos_cd(d_bbs)
        bcc     ko
ok:     sec
        rts
ko:     clc
        rts
}
d_sd:   .text   "/SD"
        .byte   0
d_usb0: .text   "/USB0"
        .byte   0
d_usb:  .text   "/USB1"
        .byte   0
dr_lo:  .byte   <d_sd, <d_usb0, <d_usb
dr_hi:  .byte   >d_sd, >d_usb0, >d_usb
dr_i:   .byte   0
d_bbs:  .text   "BBS"
        .byte   0

// ouvre en écriture le fichier dont le nom est en p0. C = 1 si accepté.
dos_create: {
        lda     #ATTR_WRITE
        sta     cmd + 2
        lda     #DOS_OPEN
        ldy     #3
        jmp     dos_path
}

// écrit les dl_n octets de dbuf. C = 1 si accepté (WRITE_DATA peut répondre sans statut).
dos_write: {
        lda     #DOS_WRITE
        sta     cmd + 1
        lda     #0
        sta     cmd + 2
        sta     cmd + 3
        ldx     #0
l:      cpx     dl_n
        beq     go
        lda     dbuf,x
        sta     cmd + 4,x
        inx
        bne     l
go:     txa
        clc
        adc     #4
        tax
        jsr     dos_exec
        bcs     e
        lda     uci_bloquee
        bne     ko
        lda     stat_n              // pas de statut : accepté
        bne     ko
        sec
        rts
ko:     clc
e:      rts
}

dos_close: {
        lda     #DOS_CLOSE
        sta     cmd + 1
        ldx     #2
        jmp     dos_exec
}

// ---------------------------------------------------------------- nombres

// num (16 bits) écrit en décimal
print_word: {
        lda     #0
        sta     pw_any
        ldx     #0
d:      ldy     #0                  // chiffre = nombre de soustractions de pw_tab[x]
l:      lda     num
        sec
        sbc     pw_lo,x
        pha
        lda     num + 1
        sbc     pw_hi,x
        bcc     done
        sta     num + 1
        pla
        sta     num
        iny
        bne     l
done:   pla
        tya
        bne     show
        lda     pw_any
        bne     show
        cpx     #4
        bne     next
show:   tya
        ora     #'0'
        jsr     putc
        lda     #1
        sta     pw_any
next:   inx
        cpx     #5
        bne     d
        rts
}
pw_lo:  .byte <10000, <1000, <100, <10, <1
pw_hi:  .byte >10000, >1000, >100, >10, >1
pw_any: .byte 0

// A = chiffre hexadécimal ASCII -> 0-15
hexval: {
        cmp     #'A'
        bcc     dig
        sbc     #'A' - 10
        rts
dig:    sec
        sbc     #'0'
        rts
}

// ---------------------------------------------------------------- écran des fichiers

files: {
        jsr     sync
        bcs     !+
        jmp     connection_lost
!:      jsr     tx_reset
        :tx("FILES|")
        lda     cur_page
        jsr     tx_byte
        jsr     send_tx
        jsr     header
        :ink(WHITE)
        :at(14, 0)
        :print("downloads")
        lda     #0
        sta     nitems
l:      jsr     wait_reply
        bcs     !+
        jmp     connection_lost
!:      jsr     is_end
        bcc     !+
        jmp     done
!:      cmp     #'D'
        bne     l
        lda     nitems
        cmp     #LIST_MAX
        bcs     l
        jsr     keep_id             // D|id|taille|nom|description
        ldx     nitems
        lda     fl_lo,x
        sta     p1
        lda     fl_hi,x
        sta     p1 + 1
        ldx     #3
        jsr     field
        ldy     #16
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
        ldx     #3
        jsr     field
        ldx     #16
        jsr     print_field
        lda     #22
        sta     cx
        :ink(GRAY2)
        ldx     #2
        jsr     field
        ldx     #6
        jsr     print_field
        :print(" bytes")
        inc     cy
        lda     #4
        sta     cx
        :ink(GRAY3)
        ldx     #4
        jsr     field
        ldx     #34
        jsr     print_field
        inc     nitems
        jmp     l
done:   jsr     read_end
        jsr     show_page
        lda     nitems
        bne     !+
        :ink(GRAY3)
        :at(2, 5)
        :print("No files yet.")
!:      :help("1-9 download  R run  <> page  F7 back")
keys:   jsr     list_select
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      cmp     #K_RETURN
        beq     get
        cmp     #K_RIGHT
        beq     next
        pha
        jsr     upkey
        cmp     #'R'
        bne     !+
        pla
        lda     nitems
        beq     keys
        jmp     run_file
!:      pla
        cmp     #K_LEFT
        beq     prev
        cmp     #K_F7
        beq     back
        cmp     #K_STOP
        bne     keys
back:   jmp     menu
next:   lda     cur_page
        cmp     cur_pages
        bcs     keys
        inc     cur_page
        lda     #0
        sta     sel
        jmp     files
prev:   lda     cur_page
        cmp     #2
        bcc     keys
        dec     cur_page
        lda     #0
        sta     sel
        jmp     files
get:    lda     nitems
        beq     keys
        jmp     download
}

// p0 = nom du fichier choisi
sel_name: {
        ldx     sel
        lda     fl_lo,x
        sta     p0
        lda     fl_hi,x
        sta     p0 + 1
        rts
}

// texte en p0 (fini par 0) ajouté à dl_tmp
dt_str: {
        ldy     #0
l:      lda     (p0),y
        beq     e
        sty     ysave2
        jsr     dt_char
        ldy     ysave2
        iny
        bne     l
e:      rts
}

// note composée : dl_tmp
note_tmp: {
        lda     #<dl_tmp
        sta     p0
        lda     #>dl_tmp
        sta     p0 + 1
        jmp     show_note
}

// Téléchargement du fichier choisi vers <racine>/BBS/<nom>
download: {
        jsr     dt_reset            // « Download name? (Y/N) »
        :dt_text("Download ")
        jsr     sel_name
        jsr     dt_str
        :dt_text("? (Y/N)")
        jsr     note_tmp
        jsr     idle_key
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      jsr     upkey
        cmp     #'Y'
        beq     !+
        jmp     files
!:      jsr     sync
        bcs     !+
        jmp     connection_lost
!:      :note("Opening the folder...")
        lda     #1
        sta     dl_mk
        jsr     dos_folder
        bcs     !+
        :note("No SD card or USB stick (folder BBS).")
        jmp     fail
!:      jsr     sel_name
        jsr     dos_create
        bcs     !+
        :note("Cannot create the file.")
        jmp     fail
!:      jsr     tx_reset
        :tx("GET|")
        jsr     tx_sel_id
        jsr     send_tx
        lda     #0
        sta     dl_got
        sta     dl_got + 1
        sta     dl_sum
        sta     dl_sum + 1
        sta     dl_err
l:      jsr     wait_reply
        bcs     !+
        jsr     dos_close           // connexion perdue : fichier fermé (incomplet)
        jmp     connection_lost
!:      lda     line
        cmp     #'X'
        beq     data
        jsr     dos_close
        jsr     is_end
        bcc     lb0_385
        jmp     end
lb0_385:
        jsr     show_err            // ERR
        jmp     fail
data:   ldy     #2                  // X|hex : décodage dans dbuf
        ldx     #0
dl_hex: lda     line,y
        beq     dl_dec
        jsr     hexval
        asl
        asl
        asl
        asl
        sta     dl_b
        iny
        lda     line,y
        beq     dl_dec
        jsr     hexval
        ora     dl_b
        sta     dbuf,x
        clc                         // somme et compte
        adc     dl_sum
        sta     dl_sum
        bcc     !+
        inc     dl_sum + 1
!:      inc     dl_got
        bne     !+
        inc     dl_got + 1
!:      inx
        iny
        cpx     #64
        bne     dl_hex
dl_dec: stx     dl_n
        lda     dl_err              // après une erreur d'écriture on lit la suite sans écrire
        bne     prog
        jsr     dos_write
        bcs     prog
        lda     #1
        sta     dl_err
prog:   :ink(YELLOW)                // progression
        lda     #NOTE_MENU
        tax
        jsr     clrrows
        :at(1, NOTE_MENU)
        :print("Received ")
        lda     dl_got
        sta     num
        lda     dl_got + 1
        sta     num + 1
        jsr     print_word
        :print(" bytes")
        jmp     l
end:    lda     dl_err
        beq     !+
        :note("Card write error: file incomplete.")
        jmp     fail
!:      ldx     #1                  // END|taille|somme
        jsr     field
        jsr     parse_num
        lda     num
        cmp     dl_got
        bne     bad
        lda     num + 1
        cmp     dl_got + 1
        bne     bad
        ldx     #2
        jsr     field
        jsr     parse_num
        lda     num
        cmp     dl_sum
        bne     bad
        lda     num + 1
        cmp     dl_sum + 1
        bne     bad
        jsr     dt_reset            // « Saved: /SD/BBS/name »
        :dt_text("Saved: ")
        lda     dl_root
        sta     p0
        lda     dl_root + 1
        sta     p0 + 1
        jsr     dt_str
        :dt_text("/BBS/")
        jsr     sel_name
        jsr     dt_str
        jsr     note_tmp
        jmp     wait
bad:    :note("Transfer error: please try again.")
fail:   lda     uci_bloquee
        beq     wait
        jmp     frozen
wait:   jsr     sel_row             // reste sur la liste (message visible jusqu'à la prochaine action) ;
        jsr     invert_row          // list_select redessine la barre : on l'enlève d'abord
        jmp     files.keys
}

// ---------------------------------------------------------------- lancer un programme téléchargé
// Le fichier (/SD/BBS/nom, ou /USB1/BBS) est lu en RUN_BUF..RUN_END, le BBS se déconnecte proprement, puis un petit
// chargeur recopié dans le tampon cassette ($033C) place le programme à son adresse, remet le C64 dans un état propre
// (E/S, vecteurs, écran, BASIC) et le démarre : RUN s'il commence en $0801, saut à son adresse sinon.

        .const RUN_BUF = $5000
        .const RUN_END = $C000              // 28 Ko au plus ($C000 = écran et caractères du BBS)
        .const CASS = $033C

// lit le fichier p0 en RUN_BUF. C = 1 : rl_addr = adresse de chargement, rl_len = longueur (sans l'en-tête de 2 octets).
// C = 0 : rl_err = 0 fichier absent, 1 trop grand, 2 pas un programme lançable (ou uci_bloquee)
load_file: {
        lda     #0
        sta     rl_err
        lda     p0                  // dos_folder se sert de p0 pour les chemins : nom du fichier gardé
        sta     rl_name
        lda     p0 + 1
        sta     rl_name + 1
        lda     #0
        sta     dl_mk
        jsr     dos_folder
        bcs     !+
        rts
!:      lda     rl_name
        sta     p0
        lda     rl_name + 1
        sta     p0 + 1
        lda     #$01                // lecture
        sta     cmd + 2
        lda     #DOS_OPEN
        ldy     #3
        jsr     dos_path
        bcs     !+
        rts
!:      lda     #2                  // fichier ouvert : un refus ne vient plus de son absence
        sta     rl_err
        lda     #<RUN_BUF
        sta     dp
        lda     #>RUN_BUF
        sta     dp + 1
        lda     #0
        sta     rl_hdr
        sta     rl_big
blk:    lda     #$04                // READ_DATA, 128 octets
        sta     cmd + 1
        lda     #128
        sta     cmd + 2
        lda     #0
        sta     cmd + 3
        ldx     #4
        jsr     dos_exec
        lda     uci_bloquee
        beq     lb0_534
        jmp     ko
lb0_534:
        ldx     #0
c:      cpx     rep_n
        beq     eob
        lda     rep,x
        ldy     rl_hdr              // 2 premiers octets : adresse de chargement
        cpy     #2
        bcs     data
        sta     rl_addr,y
        inc     rl_hdr
        jmp     nx
data:   ldy     dp + 1
        cpy     #>RUN_END
        bcc     !+
        ldy     #1                  // trop grand : on lit jusqu'au bout sans écrire
        sty     rl_big
        jmp     nx
!:      ldy     #0
        sta     (dp),y
        inc     dp
        bne     nx
        inc     dp + 1
nx:     inx
        jmp     c
eob:    lda     rep_n
        cmp     #128
        beq     blk
        jsr     dos_close           // fichier fermé : les refus suivants vont à bad (sans refermer)
        lda     rl_big
        bne     big
        lda     dp                  // longueur = dp - RUN_BUF
        sec
        sbc     #<RUN_BUF
        sta     rl_len
        lda     dp + 1
        sbc     #>RUN_BUF
        sta     rl_len + 1
        ora     rl_len
        beq     bad
        lda     rl_hdr
        cmp     #2
        bne     bad
        lda     rl_addr + 1         // il faut au moins $0800 (le chargeur est en $033C)
        cmp     #$08
        bcc     bad
        lda     rl_addr             // fin (adresse + longueur) au plus $D000 (pas d'écriture dans les E/S)
        clc
        adc     rl_len
        sta     rl_end
        lda     rl_addr + 1
        adc     rl_len + 1
        sta     rl_end + 1
        bcs     bad
        cmp     #$D0
        bcc     ok
        bne     bad
        lda     rl_end
        bne     bad
ok:     sec
        rts
ko:     jsr     dos_close
bad:    clc
        rts
big:    lda     #1
        sta     rl_err
        clc
        rts
}
rl_addr: .word 0
rl_name: .word 0
rl_len: .word 0
rl_end: .word 0
rl_hdr: .byte 0
rl_big: .byte 0
rl_err: .byte 0

// R dans la liste des fichiers : lancer le fichier choisi
run_file: {
        jsr     dt_reset            // « Run name? The BBS will log off. (Y/N) »
        :dt_text("Run ")
        jsr     sel_name
        jsr     dt_str
        :dt_text("? You will log off. (Y/N)")
        jsr     note_tmp
        jsr     idle_key
        cmp     #0
        bne     !+
        jmp     connection_lost
!:      jsr     upkey
        cmp     #'Y'
        beq     !+
        jmp     files
!:      jsr     sync
        bcs     !+
        jmp     connection_lost
!:      :note("Loading from the SD card...")
        jsr     sel_name
        jsr     load_file
        bcc     !+
        jmp     go
!:      lda     uci_bloquee
        beq     !+
        jmp     frozen
!:      lda     rl_err
        bne     !+
        :note("Not found: download it first.")
        jmp     stay
!:      cmp     #1
        bne     !+
        :note("Too big to run here (28 KB max).")
        jmp     stay
!:      :note("Can't run this file (not a program).")
stay:
        jsr     sel_row
        jsr     invert_row
        jmp     files.keys
go:     :note("Logging off, starting the program...")
        jsr     net_quit
        ldx     #0                  // chargeur dans le tampon cassette (plus de 128 octets : pas de dex/bpl)
!:      lda     cass_img,x
        sta     CASS,x
        inx
        cpx     #cass_end - cass_code
        bne     !-
        lda     rl_addr
        sta     cs_dst
        sta     cs_jmp
        lda     rl_addr + 1
        sta     cs_dst + 1
        sta     cs_jmp + 1
        lda     rl_len
        sta     cs_cnt
        lda     rl_len + 1
        sta     cs_cnt + 1
        lda     rl_end
        sta     cs_end
        lda     rl_end + 1
        sta     cs_end + 1
        jmp     CASS
}

#import "launch.asm"

fl_lo:  .fill LIST_MAX, <(file_names + i * 17)
fl_hi:  .fill LIST_MAX, >(file_names + i * 17)
file_names: .fill LIST_MAX * 17, 0
dl_root: .word 0
dl_mk:  .byte 1
saved:  .byte 0             // identifiants enregistrés sur la carte (connexion automatique)

// ---------------------------------------------------------------- connexion automatique : /SD/BBS/bbs.cfg = « pseudo|motdepasse »

cfg_name: .text "bbs.cfg"
        .byte   0

        .macro cfg_p0() {
        lda     #<cfg_name
        sta     p0
        lda     #>cfg_name
        sta     p0 + 1
        }

// lit bbs.cfg : C = 1 et nick, pass, have_creds = saved = 1 si le fichier contient des identifiants valables
creds_load: {
        lda     #0
        sta     dl_mk
        jsr     dos_folder
        bcs     lb0_510
        jmp     ko
lb0_510:
        :cfg_p0()
        lda     #$01                // lecture
        sta     cmd + 2
        lda     #DOS_OPEN
        ldy     #3
        jsr     dos_path
        bcc     ko
        lda     #$04                // READ_DATA, 40 octets
        sta     cmd + 1
        lda     #40
        sta     cmd + 2
        lda     #0
        sta     cmd + 3
        ldx     #4
        jsr     dos_exec
        ldx     #0
c:      cpx     rep_n
        beq     t
        cpx     #40
        beq     t
        lda     rep,x
        sta     dbuf,x
        inx
        bne     c
t:      lda     #0
        sta     dbuf,x
        jsr     dos_close
        ldx     #0                  // pseudo jusqu'à '|'
n:      lda     dbuf,x
        beq     ko
        cmp     #'|'
        beq     np
        cpx     #12
        bcs     ko
        sta     nick,x
        inx
        bne     n
np:     lda     #0
        sta     nick,x
        cpx     #3
        bcc     ko
        inx
        ldy     #0                  // mot de passe jusqu'à la fin de ligne
p:      lda     dbuf,x
        beq     pe
        cmp     #10
        beq     pe
        cmp     #13
        beq     pe
        cpy     #16
        bcs     ko
        sta     pass,y
        inx
        iny
        bne     p
pe:     lda     #0
        sta     pass,y
        cpy     #4
        bcc     ko
        lda     #1
        sta     have_creds
        sta     saved
        sec
        rts
ko:     lda     #0
        sta     nick
        sta     pass
        clc
        rts
}

// écrit nick|pass dans bbs.cfg. C = 1 si réussi.
creds_save: {
        lda     #1
        sta     dl_mk
        jsr     dos_folder
        bcc     ko
        :cfg_p0()
        jsr     dos_create
        bcc     ko
        ldx     #0
        ldy     #0
n:      lda     nick,y
        beq     nd
        sta     dbuf,x
        inx
        iny
        bne     n
nd:     lda     #'|'
        sta     dbuf,x
        inx
        ldy     #0
p:      lda     pass,y
        beq     pd
        sta     dbuf,x
        inx
        iny
        bne     p
pd:     lda     #10
        sta     dbuf,x
        inx
        stx     dl_n
        jsr     dos_write
        php
        jsr     dos_close
        plp
        rts
ko:     clc
        rts
}

// vide bbs.cfg (une fin de ligne seule : plus d'identifiants)
creds_forget: {
        lda     #0
        sta     saved
        sta     have_creds
        sta     dl_mk
        jsr     dos_folder
        bcc     e
        :cfg_p0()
        jsr     dos_create
        bcc     e
        lda     #10
        sta     dbuf
        lda     #1
        sta     dl_n
        jsr     dos_write
        jsr     dos_close
e:      rts
}
dl_got: .word 0
dl_sum: .word 0
dl_n:   .byte 0
dl_b:   .byte 0
dl_err: .byte 0
dbuf:   .fill 64, 0
