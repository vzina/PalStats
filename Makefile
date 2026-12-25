# PalStats 便捷命令
CONFIG ?= debug

.PHONY: app run test clean build

build:
	swift build -c $(CONFIG)

app:
	./Scripts/make_app.sh $(CONFIG)

run: app
	open build/PalStats.app

test:
	swift test

clean:
	rm -rf build .build
