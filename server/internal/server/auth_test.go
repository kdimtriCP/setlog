package server

import (
	"testing"

	"github.com/stretchr/testify/require"
)

func TestAuthRejectsEmptyToken(t *testing.T) {
	_, err := Auth("")

	require.EqualError(t, err, "AUTH_TOKEN is empty")
}
