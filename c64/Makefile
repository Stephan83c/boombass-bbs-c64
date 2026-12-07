# Client C64 du BBS boombass.net (Kick Assembler 5.25, Java).
#   make [SERVER=boombass.net] [PORT=6480]      build/bbs.prg
#   make deploy [ULTIMATE=192.168.1.27]         envoie et lance sur l'Ultimate (aucun socket ouvert : quitter par Q avant)
#   Tests locaux : make deploy SERVER=192.168.1.55 PORT=6464 (serveur : cd ../server && python3 -m bbs --port 6464)
KICKASS  ?= $(HOME)/KickAssembler/KickAss.jar
SERVER   ?= boombass.net
PORT     ?= 6480
VERSION  ?= 1.2
ULTIMATE ?= 192.168.1.27
PRG      := build/bbs.prg
KICK      = java -jar $(KICKASS)

.PHONY: all clean deploy FORCE
all: $(PRG)

build/options: FORCE
	@mkdir -p build; echo '$(SERVER) $(PORT) $(VERSION)' | cmp -s - $@ || echo '$(SERVER) $(PORT) $(VERSION)' > $@

$(PRG): $(wildcard src/*.asm) Makefile build/options
	$(KICK) src/main.asm -odir $(CURDIR)/build -o $(CURDIR)/$(PRG) -symbolfile :SERVER=$(SERVER) :PORT=$(PORT) :VERSION=$(VERSION)

deploy: $(PRG)
	curl -sS -X POST --data-binary @$(PRG) http://$(ULTIMATE)/v1/runners:run_prg

clean:
	rm -rf build
