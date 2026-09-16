MODULE := github.com/kdimtricp/setlog/server

.PHONY: build run test lint vuln verify tidy
build:  ; go build ./...
run:    ; go run ./cmd/api
test:   ; go test ./... -race -count=1
lint:   ; golangci-lint run ./...
vuln:   ; go run golang.org/x/vuln/cmd/govulncheck@v1.7.0 ./...
verify: ; $(MAKE) build && $(MAKE) lint && $(MAKE) test && $(MAKE) vuln
tidy:   ; go mod tidy
