// Banc VICE du chargeur (launch.asm) : jukebox-sid.prg embarqué en RUN_BUF, puis lancement comme le fait le BBS.
// java -jar KickAss.jar tests/runtest.asm -o build/runtest.prg :PRG=chemin/vers/programme.prg
        .const RUN_BUF = $5000
        .const CASS = $033C
        .var prg = LoadBinary(cmdLineVars.get("PRG"))
        .const LOAD = prg.uget(0) + prg.uget(1) * 256
        .const LEN = prg.getSize() - 2
:BasicUpstart2(start)
        * = $0810
start:  sei
        lda     #$36
        sta     $01
        lda     #$C0                // comme le BBS : écran du KERNAL déplacé, banque VIC 3
        sta     $0288
        lda     $DD00
        and     #$FC
        sta     $DD00
        ldx     #0                  // chargeur dans le tampon cassette (plus de 128 octets : pas de dex/bpl)
!:      lda     cass_img,x
        sta     CASS,x
        inx
        cpx     #cass_end - cass_code
        bne     !-
        lda     #<LOAD
        sta     cs_dst
        sta     cs_jmp
        lda     #>LOAD
        sta     cs_dst + 1
        sta     cs_jmp + 1
        lda     #<LEN
        sta     cs_cnt
        lda     #>LEN
        sta     cs_cnt + 1
        lda     #<(LOAD + LEN)
        sta     cs_end
        lda     #>(LOAD + LEN)
        sta     cs_end + 1
        jmp     CASS
#import "../src/launch.asm"
        * = RUN_BUF
        .fill LEN, prg.uget(i + 2)
