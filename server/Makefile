MODULE := github.com/kdimtricp/setlog/server

export DSN

.PHONY: build run test lint verify tidy
build:  ; go build ./...
run:    ; go run ./cmd/api
test:   ; go test ./... -race -count=1
lint:   ; golangci-lint run ./...
verify: ; $(MAKE) build && $(MAKE) lint && $(MAKE) test
tidy:   ; go mod tidy
