.PHONY: build debug run test clean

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
