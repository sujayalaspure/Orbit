.PHONY: build debug run test clean release

build:
	./scripts/bundle.sh release

debug:
	./scripts/bundle.sh debug

run: build
	-pkill -x Orbit
	open build/Orbit.app

test:
	swift test

clean:
	rm -rf .build build

# make release VERSION=0.2.0 [NOTES=notes.md]   (add DRY_RUN=1 to only build and zip)
release:
	./scripts/release.sh $(VERSION) $(if $(NOTES),-n $(NOTES)) $(if $(DRY_RUN),--dry-run)
