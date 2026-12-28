MOIL ?= moil
PREFIX ?= $(HOME)/.local
BUILD_DIR ?= build

.PHONY: all install test
all: $(BUILD_DIR)/mpkg

# This preview's registry client uses the native toolchain's host ABI.
# Keep the trusted input set explicit and exclude all fixture programs.
CLIENT_SOURCES := ../OfficialSession.moi SessionHost.moi RegistryOrigin.moi CompiledLibrary.moi LibraryRegistry.moi GitHubLogin.moi Main.moi PackageCatalog.moi \
    PackageDigest.moi PackageLock.moi PackageManager.moi ProjectProperties.moi \
    ProjectReport.moi ProjectText.moi RegistryHttp.moi RegistryStore.moi

LOCAL_SOURCES := $(filter-out Main.moi,$(CLIENT_SOURCES)) fixtures/LocalClient.moi
$(BUILD_DIR)/client.moi: $(CLIENT_SOURCES)
$(BUILD_DIR)/local.moi: $(LOCAL_SOURCES)
$(BUILD_DIR)/client.moi $(BUILD_DIR)/local.moi: Makefile
	mkdir -p "$(BUILD_DIR)"
	{ printf 'package mpkg\nimport moilang.library.io.Console\nimport moilang.library.runtime.Runtime\n'; \
	  sed '/^package /d; /^import /d; s/: unit /: void /g; s/EnvironmentVariables\.get(/Runtime.environment(/g' $(filter %.moi,$^); \
	} > "$@"

$(BUILD_DIR)/mpkg: $(BUILD_DIR)/client.moi
$(BUILD_DIR)/local: $(BUILD_DIR)/local.moi
$(BUILD_DIR)/mpkg $(BUILD_DIR)/local:
	MOIS_NATIVE_SELF_BUILD=1 "$(MOIL)" "$<" "$@.s" native
	$(CC) "$@.s" -o "$@"

install: all
	install -d "$(DESTDIR)$(PREFIX)/bin"
	install -m 755 "$(BUILD_DIR)/mpkg" "$(DESTDIR)$(PREFIX)/bin/mpkg"

test: all $(BUILD_DIR)/storage
	"$(MOIL)" run Contracts.moi
	"$(MOIL)" build Contracts.moi --native -o "$(BUILD_DIR)/contracts"
	"$(BUILD_DIR)/contracts"
	"$(BUILD_DIR)/storage"
	"$(BUILD_DIR)/mpkg" --help
	$(MAKE) integration publication

.PHONY: integration
integration: all $(BUILD_DIR)/local
	@set -eu; work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
		unset GATEWAY_INTERFACE MOIL_REGISTRY_ROOT; \
		cp -R fixtures/. "$$work/"; \
		mpkg="$(abspath $(BUILD_DIR))/local"; installed="$(abspath $(BUILD_DIR))/mpkg"; compiler=$$(command -v "$(MOIL)"); \
		case "$$compiler" in /*) ;; *) compiler="$$PWD/$$compiler" ;; esac; \
		cd "$$work/proxy"; MPKG_PROXY=https://wrong.invalid MOIL_REGISTRY=https://wrong.invalid MOIL="$$compiler" "$$installed" run; \
		cd "$$work"; mkdir registry clean; export MPKG_TEST_DIRECTORY="$$PWD/registry"; \
		cd math; "$$mpkg" publish First Second; \
		if "$$mpkg" publish First Second; then exit 1; fi; \
		cd "$$work/lib"; "$$mpkg" add demo.math '^1.0.0'; "$$mpkg" publish Answer; \
		cd "$$work/app"; "$$mpkg" add demo.lib '^1.0.0'; "$$mpkg" update; \
		"$$compiler" build Main.moi -o app.mlbc; \
		cp Main.moi moilang.properties moislang.properties mod.deps mod.lock "$$work/clean/"; \
		"$$mpkg" yank demo.math 1.0.0; \
		cd "$$work/clean"; "$$mpkg" fetch; unset MPKG_TEST_DIRECTORY; "$$mpkg" fetch --offline; \
		"$$compiler" build Main.moi -o app.mlbc; cmp app.mlbc "$$work/app/app.mlbc"; \
		status=0; MOIL="$$compiler" "$$mpkg" run Main.moi || status=$$?; test "$$status" = 42; \
		"$$compiler" build Main.moi --native -o ./app; \
		status=0; ./app || status=$$?; test "$$status" = 42; \
		for blob in .moil-*-Answer.moipkg; do printf 'broken' > "$$blob"; done; \
		if "$$mpkg" fetch --offline; then exit 1; fi; \
		if "$$compiler" build Main.moi -o rejected.mlbc >log; then exit 1; fi; \
		grep MOISL6020 log; \
		cd "$$work/app"; echo 'demo.lib 2.0.0' >mod.deps; \
		if "$$compiler" check Main.moi >log; then exit 1; fi; \
		grep MOISL6019 log; echo 'PASS mpkg integration'

.PHONY: publication
publication: all $(BUILD_DIR)/local $(BUILD_DIR)/publisher-contracts
	@set -eu; work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
		unset GATEWAY_INTERFACE MOIL_REGISTRY_ROOT MOIL_REGISTRY_TOKEN; \
		client="$(abspath $(BUILD_DIR))/local"; contracts="$(abspath $(BUILD_DIR))/publisher-contracts"; \
		compiler=$$(command -v "$(MOIL)"); case "$$compiler" in /*) ;; *) compiler="$$PWD/$$compiler" ;; esac; \
		cd "$$work"; mkdir private registry app; export MPKG_PROXY=https://invalid.example MOIL_REGISTRY=https://invalid.example HOME="$$work" MOIL="$$compiler" MPKG_TEST_DIRECTORY="$$work/registry"; \
		"$$client" init --lib team.math; "$$client" publish; \
		if "$$client" publish --lib build/team.math.mon; then exit 1; fi; \
		"$$contracts" github:1 0.1.0 created; "$$contracts" github:2 0.2.0 forbidden; \
		"$$contracts" github:1 0.1.0 conflict; "$$contracts" github:1 0.2.0 created; \
		printf 'root.package=team.math\nproject.version=0.2.0\n' > moilang.properties; \
		"$$client" publish; "$$client" search --lib | grep 'team.math 0.2.0'; \
		cd app; echo root.package=customer > moilang.properties; \
		printf '%s\n' 'package customer' 'import team.math.Calculator' 'func main(): int { return Calculator().twice(21) }' > Main.moi; \
		"$$client" install team.math 0.1.0; "$$client" install team.math; unset MPKG_TEST_DIRECTORY; \
		result=0; "$$client" run || result=$$?; test "$$result" = 42; echo 'PASS compiled publishing'

$(BUILD_DIR)/storage: StorageContracts.moi
$(BUILD_DIR)/publisher-contracts: PublisherContracts.moi
$(BUILD_DIR)/storage $(BUILD_DIR)/publisher-contracts: $(BUILD_DIR)/client.moi
	sed '/^func main(): int {/,/^}/d' "$(BUILD_DIR)/client.moi" > "$@.moi"
	sed '/^package /d; /^import /d' $(filter %Contracts.moi,$^) >> "$@.moi"
	MOIS_NATIVE_SELF_BUILD=1 "$(MOIL)" "$@.moi" "$@.s" native
	$(CC) "$@.s" -o "$@"
