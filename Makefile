SWIFT_SOURCES := Package.swift Sources Tests

.PHONY: check format

check:
	swift format lint --strict --parallel --recursive $(SWIFT_SOURCES)

format:
	swift format format --in-place --parallel --recursive $(SWIFT_SOURCES)
