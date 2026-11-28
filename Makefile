.PHONY: format format-check

format:
	swift format format --in-place --recursive "trackpad player"

format-check:
	swift format lint --strict --recursive "trackpad player"
