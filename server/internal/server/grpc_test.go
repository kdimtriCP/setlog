package server

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"database/sql"
	"encoding/pem"
	"fmt"
	"io/fs"
	"log/slog"
	"math/big"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/health/grpc_health_v1"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

const testToken = "t0ken"

func openDB(t *testing.T) *sql.DB {
	t.Helper()

	db, err := data.Open(conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")})
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	require.NoError(t, data.Migrate(context.Background(), db))

	return db
}

func serve(t *testing.T, db *sql.DB, c conf.Server) string {
	t.Helper()

	auth, err := Auth(testToken)
	require.NoError(t, err)
	sync := service.NewSyncService(biz.NewSync(
		biz.NewEventLog(data.NewEventStore(db), service.DecodePayload),
		data.NewCursorStore(db),
		data.NewSyncStatsStore(db),
	))
	c.GRPCAddr = "127.0.0.1:0"
	c.RequestTimeout = 5 * time.Second

	srv, err := NewGRPC(c, auth, sync, slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	endpoint, err := srv.Endpoint()
	require.NoError(t, err)
	go func() { _ = srv.Start(context.Background()) }()
	t.Cleanup(func() { _ = srv.Stop(context.Background()) })

	return endpoint.Host
}

func dial(t *testing.T, addr string, creds credentials.TransportCredentials) *grpc.ClientConn {
	t.Helper()

	conn, err := grpc.NewClient(addr, grpc.WithTransportCredentials(creds))
	require.NoError(t, err)
	t.Cleanup(func() { _ = conn.Close() })

	return conn
}

func newClient(t *testing.T, db *sql.DB) setlogv1.SyncServiceClient {
	t.Helper()

	return setlogv1.NewSyncServiceClient(dial(t, serve(t, db, conf.Server{}), insecure.NewCredentials()))
}

func authed(t *testing.T) context.Context {
	return metadata.AppendToOutgoingContext(t.Context(), "authorization", "Bearer "+testToken)
}

func eventUUID(i int) string {
	return fmt.Sprintf("00000000-0000-4000-8000-%012d", i)
}

func header(i int, op setlogv1.Op, kind setlogv1.EntityKind, entityID string) *setlogv1.Event {
	return &setlogv1.Event{
		EventId:    eventUUID(i),
		DeviceId:   "phone-1",
		DeviceSeq:  int64(i),
		OccurredAt: timestamppb.New(time.Date(2026, 9, 15, 10, 0, i, 123456789, time.UTC)),
		Op:         op,
		Kind:       kind,
		EntityId:   entityID,
	}
}

func exerciseUpsert(i int, id string) *setlogv1.Event {
	e := header(i, setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_EXERCISE, id)
	e.Payload = &setlogv1.Event_Exercise{Exercise: &setlogv1.Exercise{Id: id, Name: "squat"}}

	return e
}

func setUpsert(i int, id string) *setlogv1.Event {
	e := header(i, setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_SET, id)
	e.Payload = &setlogv1.Event_Set{Set: &setlogv1.Set{Id: id, WeightKg: 100, Reps: 5}}

	return e
}

func setDelete(i int, id string) *setlogv1.Event {
	return header(i, setlogv1.Op_OP_DELETE, setlogv1.EntityKind_ENTITY_KIND_SET, id)
}

func TestPushPullRoundTrip(t *testing.T) {
	db := openDB(t)
	client := newClient(t, db)
	pushed := []*setlogv1.Event{exerciseUpsert(1, "ex-1"), setUpsert(2, "set-1"), setDelete(3, "set-1")}

	res, err := client.Push(authed(t), &setlogv1.PushRequest{DeviceId: "phone-1", Events: pushed})
	require.NoError(t, err)
	require.Equal(t, int64(3), res.GetLastServerSeq())

	page, err := client.Pull(authed(t), &setlogv1.PullRequest{DeviceId: "phone-1"})
	require.NoError(t, err)
	require.Len(t, page.GetEvents(), 3)
	for i, got := range page.GetEvents() {
		want := proto.CloneOf(pushed[i])
		want.ServerSeq = int64(i + 1)
		require.True(t, proto.Equal(want, got), "event %d:\nwant %v\ngot  %v", i, want, got)
	}
	require.Equal(t, int64(3), page.GetNextAfterServerSeq())
	require.False(t, page.GetHasMore())

	var seq int64
	require.NoError(t, db.QueryRow(`SELECT last_server_seq FROM device_cursors WHERE device_id = 'phone-1'`).
		Scan(&seq))
	require.Equal(t, int64(3), seq)
}

func TestPushTwiceIsNoop(t *testing.T) {
	client := newClient(t, openDB(t))
	req := &setlogv1.PushRequest{
		DeviceId: "phone-1",
		Events:   []*setlogv1.Event{exerciseUpsert(1, "ex-1"), setUpsert(2, "set-1"), setDelete(3, "set-1")},
	}

	for range 2 {
		res, err := client.Push(authed(t), req)
		require.NoError(t, err)
		require.Equal(t, int64(3), res.GetLastServerSeq())
	}

	page, err := client.Pull(authed(t), &setlogv1.PullRequest{})
	require.NoError(t, err)
	require.Len(t, page.GetEvents(), 3)
}

func TestPullPagesWithCursor(t *testing.T) {
	client := newClient(t, openDB(t))
	events := make([]*setlogv1.Event, 0, 5)
	for i := range 5 {
		events = append(events, setDelete(i+1, fmt.Sprintf("set-%d", i+1)))
	}
	_, err := client.Push(authed(t), &setlogv1.PushRequest{Events: events})
	require.NoError(t, err)

	steps := []struct {
		seqs    []int64
		hasMore bool
		next    int64
	}{
		{[]int64{1, 2}, true, 2},
		{[]int64{3, 4}, true, 4},
		{[]int64{5}, false, 5},
		{nil, false, 5},
	}

	var after int64
	for _, want := range steps {
		page, err := client.Pull(authed(t), &setlogv1.PullRequest{AfterServerSeq: after, Limit: 2})
		require.NoError(t, err)

		var seqs []int64
		for _, e := range page.GetEvents() {
			seqs = append(seqs, e.GetServerSeq())
		}
		require.Equal(t, want.seqs, seqs, "after %d", after)
		require.Equal(t, want.hasMore, page.GetHasMore(), "after %d", after)
		require.Equal(t, want.next, page.GetNextAfterServerSeq(), "after %d", after)
		after = page.GetNextAfterServerSeq()
	}
}

func TestUnauthenticated(t *testing.T) {
	conn := dial(t, serve(t, openDB(t), conf.Server{}), insecure.NewCredentials())
	client := setlogv1.NewSyncServiceClient(conn)

	cases := []struct {
		name string
		ctx  context.Context
	}{
		{"no metadata", t.Context()},
		{"wrong token", metadata.AppendToOutgoingContext(t.Context(), "authorization", "Bearer wrong")},
		{"token without Bearer", metadata.AppendToOutgoingContext(t.Context(), "authorization", testToken)},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := client.Pull(tc.ctx, &setlogv1.PullRequest{})
			require.Equal(t, codes.Unauthenticated, status.Code(err))
		})
	}

	health := grpc_health_v1.NewHealthClient(conn)
	_, err := health.Check(t.Context(), &grpc_health_v1.HealthCheckRequest{})
	require.Equal(t, codes.Unauthenticated, status.Code(err))
	_, err = health.Check(authed(t), &grpc_health_v1.HealthCheckRequest{})
	require.NoError(t, err)
}

func TestLimits(t *testing.T) {
	client := newClient(t, openDB(t))

	_, err := client.Pull(authed(t), &setlogv1.PullRequest{Limit: 1001})
	require.Equal(t, codes.InvalidArgument, status.Code(err))

	events := make([]*setlogv1.Event, 0, 1001)
	for i := range 1001 {
		events = append(events, setUpsert(i+1, fmt.Sprintf("set-%d", i+1)))
	}
	_, err = client.Push(authed(t), &setlogv1.PushRequest{Events: events})
	require.Equal(t, codes.InvalidArgument, status.Code(err))
	require.Contains(t, status.Convert(err).Message(), "1001 events, at most 1000")

	page, err := client.Pull(authed(t), &setlogv1.PullRequest{})
	require.NoError(t, err)
	require.Empty(t, page.GetEvents())

	res, err := client.Push(authed(t), &setlogv1.PushRequest{Events: events[:1000]})
	require.NoError(t, err)
	require.Equal(t, int64(1000), res.GetLastServerSeq())

	page, err = client.Pull(authed(t), &setlogv1.PullRequest{Limit: 1000})
	require.NoError(t, err)
	require.Len(t, page.GetEvents(), 1000)
	require.False(t, page.GetHasMore())
}

func TestInvalidEventRejectsBatch(t *testing.T) {
	client := newClient(t, openDB(t))
	bad := setDelete(2, "set-2")
	bad.Kind = 7

	_, err := client.Push(authed(t), &setlogv1.PushRequest{Events: []*setlogv1.Event{setDelete(1, "set-1"), bad}})
	require.Equal(t, codes.InvalidArgument, status.Code(err))
	require.Contains(t, status.Convert(err).Message(), "event "+eventUUID(2)+": kind 7 outside the contract")

	page, err := client.Pull(authed(t), &setlogv1.PullRequest{})
	require.NoError(t, err)
	require.Empty(t, page.GetEvents())
}

func TestInternalErrorHidesCause(t *testing.T) {
	db := openDB(t)
	client := newClient(t, db)
	require.NoError(t, db.Close())

	_, err := client.Push(authed(t), &setlogv1.PushRequest{Events: []*setlogv1.Event{setDelete(1, "set-1")}})

	require.Equal(t, codes.Internal, status.Code(err))
	require.Equal(t, "internal error", status.Convert(err).Message())
}

func writeCert(t *testing.T) (string, string, *x509.CertPool) {
	t.Helper()

	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	require.NoError(t, err)
	now := time.Now().UTC()
	tmpl := &x509.Certificate{
		SerialNumber: big.NewInt(1),
		Subject:      pkix.Name{CommonName: "127.0.0.1"},
		IPAddresses:  []net.IP{net.IPv4(127, 0, 0, 1)},
		NotBefore:    now.Add(-time.Hour),
		NotAfter:     now.Add(time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	require.NoError(t, err)
	keyDER, err := x509.MarshalECPrivateKey(key)
	require.NoError(t, err)

	dir := t.TempDir()
	certFile, keyFile := filepath.Join(dir, "cert.pem"), filepath.Join(dir, "key.pem")
	require.NoError(t, os.WriteFile(certFile, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o600))
	require.NoError(t, os.WriteFile(keyFile, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}), 0o600))

	cert, err := x509.ParseCertificate(der)
	require.NoError(t, err)
	pool := x509.NewCertPool()
	pool.AddCert(cert)

	return certFile, keyFile, pool
}

func TestTLS(t *testing.T) {
	certFile, keyFile, pool := writeCert(t)
	addr := serve(t, openDB(t), conf.Server{TLSCertFile: certFile, TLSKeyFile: keyFile})

	secure := setlogv1.NewSyncServiceClient(dial(t, addr, credentials.NewTLS(&tls.Config{RootCAs: pool})))
	_, err := secure.Pull(authed(t), &setlogv1.PullRequest{})
	require.NoError(t, err)

	plain := setlogv1.NewSyncServiceClient(dial(t, addr, insecure.NewCredentials()))
	_, err = plain.Pull(authed(t), &setlogv1.PullRequest{})
	require.Equal(t, codes.Unavailable, status.Code(err))
}

func TestNewGRPCRejectsHalfTLS(t *testing.T) {
	certFile, keyFile, _ := writeCert(t)
	auth, err := Auth(testToken)
	require.NoError(t, err)
	logger := slog.New(slog.DiscardHandler)

	_, err = NewGRPC(conf.Server{TLSCertFile: certFile}, auth, nil, logger)
	require.EqualError(t, err, "TLS_CERT_FILE is set, TLS_KEY_FILE is not")

	_, err = NewGRPC(conf.Server{TLSKeyFile: keyFile}, auth, nil, logger)
	require.EqualError(t, err, "TLS_KEY_FILE is set, TLS_CERT_FILE is not")

	missing := filepath.Join(t.TempDir(), "missing.pem")
	_, err = NewGRPC(conf.Server{TLSCertFile: certFile, TLSKeyFile: missing}, auth, nil, logger)
	require.ErrorContains(t, err, "load TLS key pair")
	require.ErrorIs(t, err, fs.ErrNotExist)
}
