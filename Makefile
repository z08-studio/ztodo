.PHONY: app run test
app:
	./Scripts/build-app.sh

run: app
	open Ztodo.app

test:
	swift test
