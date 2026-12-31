package scan

import (
	"context"
	"encoding/json"
	"path/filepath"
	"testing"
)

// A result already handed out is read without the lock (the web handler
// encodes it), so a folder rescan must not change it.
func TestRescanDoesNotChangeHandedOutResult(t *testing.T) {
	root := t.TempDir()
	writeFile(t, filepath.Join(root, "outer", "inner", "a.bin"), 100)

	s := New(Options{Root: root, DisplayRoot: "/v"})
	s.runScan(context.Background())

	held := s.Result()

	before, err := json.Marshal(held.Tree)
	if err != nil {
		t.Fatal(err)
	}

	writeFile(t, filepath.Join(root, "outer", "inner", "b.bin"), 9000)

	if err := s.RescanSubtree(context.Background(), []string{"outer", "inner"}); err != nil {
		t.Fatal(err)
	}

	after, err := json.Marshal(held.Tree)
	if err != nil {
		t.Fatal(err)
	}

	if string(before) != string(after) {
		t.Errorf("held result changed:\n%s\n%s", before, after)
	}

	if got := s.Result().Tree.Size; got != 9100 {
		t.Errorf("new total = %d, want 9100", got)
	}
}
