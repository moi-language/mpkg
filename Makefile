MOIL ?= moil
PREFIX ?= $(HOME)/.local
SOURCES := $(wildcard *.moi)
.PHONY: all test test-native install

all: mpkg.mlbc

mpkg.mlbc: $(SOURCES) moislang.properties
	"$(MOIL)" build Main.moi -o "$@"

build/mpkg: $(SOURCES) moislang.properties
	mkdir -p build
	"$(MOIL)" build Main.moi --native -o "$@"

test: mpkg.mlbc
	"$(MOIL)" run Contracts.moi
	"$(MOIL)" run LockContracts.moi
	MOIL_REGISTRY=https://invalid.example MOIL_REGISTRY_TOKEN=fixture MOIL_BKTREGISTRY_ENDPOINT= "$(MOIL)" run TransportContracts.moi
	"$(MOIL)" build ClientContracts.moi -o client-test.mlbc
	"$(MOIL)" build ProjectContracts.moi -o project-test.mlbc
	sh test.sh "$(MOIL)" "$(CURDIR)/mpkg.mlbc"

test-native: build/mpkg
	"$(MOIL)" build LockContracts.moi --native -o build/locks
	./build/locks
	"$(MOIL)" build TransportContracts.moi --native -o build/transport
	MOIL_REGISTRY=https://invalid.example MOIL_REGISTRY_TOKEN=fixture MOIL_BKTREGISTRY_ENDPOINT= ./build/transport
	"$(MOIL)" build ClientContracts.moi --native -o build/client
	"$(MOIL)" build ProjectContracts.moi --native -o build/project
	sh test.sh "$(MOIL)" "$(CURDIR)/build/mpkg" native

install: build/mpkg install-native
	install -d "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/libexec/mpkg"
	install -m 755 build/mpkg "$(DESTDIR)$(PREFIX)/libexec/mpkg/client"

.PHONY: install-native test-native-install
build/native-install: $(wildcard native-install/*.moi) native-install/moislang.properties
	mkdir -p build
ifeq ($(shell uname -sm),Darwin arm64)
	"$(MOIL)" build native-install/Main.moi --emit-asm aarch64-apple-darwin -o "$@.s"
	clang -arch arm64 "$@.s" -o "$@"
else
	"$(MOIL)" build native-install/Main.moi --native -o "$@"
endif

install-native: build/native-install
	install -d "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/libexec/mpkg"
	install -m 755 build/native-install "$(DESTDIR)$(PREFIX)/libexec/mpkg/native-install"
	install -m 755 mpkg.sh "$(DESTDIR)$(PREFIX)/bin/mpkg"
	install -d "$(DESTDIR)$(PREFIX)/share/zsh/site-functions" "$(DESTDIR)$(PREFIX)/share/bash-completion/completions"
	install -m 644 completions/_mpkg "$(DESTDIR)$(PREFIX)/share/zsh/site-functions/_mpkg"
	install -m 644 completions/mpkg.bash "$(DESTDIR)$(PREFIX)/share/bash-completion/completions/mpkg"

test-native-install: build/native-install
	sh test-native-catalog.sh
	sh test-native-install.sh
