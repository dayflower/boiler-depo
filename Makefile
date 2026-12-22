SWIFT_SOURCES := Package.swift Sources Tests

.PHONY: build test app notarize check format

build:
	swift build -c release

test:
	swift test

app:
	./scripts/build-app.sh

notarize: app
	./scripts/notarize-app.sh

check:
	swift format lint --strict --parallel --recursive $(SWIFT_SOURCES)

format:
	swift format format --in-place --parallel --recursive $(SWIFT_SOURCES)
