package conf

import "testing"

func TestServerTimeoutsAreOrdered(t *testing.T) {
	c := Load().Server
	if c.ReadHeaderTimeout <= 0 || c.ReadTimeout <= 0 || c.IdleTimeout <= 0 || c.RequestTimeout <= 0 {
		t.Fatalf("every server timeout must be positive: %+v", c)
	}
	if c.RequestTimeout >= c.WriteTimeout {
		t.Fatalf("request timeout %v must stay below write timeout %v", c.RequestTimeout, c.WriteTimeout)
	}
	if c.WriteTimeout >= c.StopTimeout {
		t.Fatalf("write timeout %v must stay below stop timeout %v", c.WriteTimeout, c.StopTimeout)
	}
}
