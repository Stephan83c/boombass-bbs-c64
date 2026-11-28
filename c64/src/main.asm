// Client du BBS boombass.net pour C64 Ultimate (protocole : docs/protocole.md). Kick Assembler.
// Programme chargé en $0801, KERNAL et IRQ normaux (clavier par GETIN), écran $0400 en jeu minuscule.
// make [SERVER=boombass.net] [PORT=6480] [VERSION=x.y]

        .const VERSION = cmdLineVars.containsKey("VERSION") ? cmdLineVars.get("VERSION") : "0.1-DEV"
        .const SERVER_HOST = cmdLineVars.get("SERVER")
        .const SERVER_PORT = cmdLineVars.containsKey("PORT") ? cmdLineVars.get("PORT").asNumber() : 6480
        .errorif SERVER_HOST == null, "serveur manquant : make SERVER=nom-ou-adresse"

        .encoding "ascii"
#import "big_size.inc"

// ---------------------------------------------------------------- page zéro (zone du BASIC, inutilisé : on ne
// retourne pas au BASIC, on quitte par un reset)
        .const p0   = $02           // pointeur de texte (2)
        .const p1   = $04           // pointeur de texte (2)
        .const scr  = $06           // case écran (2)
        .const clr  = $08           // case couleur (2)
        .const ttmp = $0A           // horloge (net.asm)
        .const cx   = $0B
        .const cy   = $0C
        .const color = $0D
        .const ysave = $0E
        .const xsave = $0F
        .const num  = $10           // nombre lu (2)
        .const s0   = $12           // défilement du chat (2)
        .const s1   = $14           // (2)
        .const dp   = $16           // tables de la visionneuse (2)

:BasicUpstart2(start)

        * = $0810 "Code"
start:  sei
        cld
        lda     #$36                // ROM BASIC coupée (RAM $A000-$BFFF libre si besoin plus tard)
        sta     $01
        cli
        jsr     clock_init
        jsr     screen_init
        jmp     main

#import "net.asm"
#import "screen.asm"
#import "lines.asm"
#import "ui.asm"
#import "forums.asm"
#import "files.asm"

// ---------------------------------------------------------------- variables (dans le fichier, à zéro)
        .encoding "ascii"
uci_bloquee: .byte 0
rep_n:   .byte 0
stat_n:  .byte 0
un:      .byte 0
us:      .byte 0
ulim:    .word 0
tu:      .word 0
ta:      .word 0
tw:      .word 0
wlim:    .word 0
cmd:     .fill 128, 0               // commande UCI ; WDATA = cmd + 3 (120 octets au plus)
rep:     .fill 128, 0
ustat:   .fill 17, 0
end_of_program:
        .errorif end_of_program > DOC, "programme trop grand (recouvre la visionneuse) : " + toHexString(end_of_program)
