.PHONY: app run test
app:
	./Scripts/build-app.sh

run: app
	open zTodo.app

test:
	swift test
