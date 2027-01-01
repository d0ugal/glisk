package scan

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// A disk that is missing at scan time must not wipe the last good result.
func TestFailedScanKeepsPreviousResult(t *testing.T) {
	root := filepath.Join(t.TempDir(), "disk")
	if err := os.Mkdir(root, 0o750); err != nil {
		t.Fatal(err)
	}

	writeFile(t, filepath.Join(root, "a.bin"), 1000)

	opts := Options{ID: "disk", Root: root, CachePath: filepath.Join(t.TempDir(), "disk.json.gz")}
	s := New(opts)
	s.runScan(context.Background())

	if err := os.Rename(root, root+"-unmounted"); err != nil {
		t.Fatal(err)
	}

	s.runScan(context.Background())

	got := s.Result()
	if got.Status.TotalBytes != 1000 || got.Tree == nil || len(got.Tree.Children) != 1 {
		t.Errorf("result after a failed scan = %+v, want the previous one", got.Status)
	}

	if got.Status.Error == "" {
		t.Error("status has no error")
	}

	if cached, err := New(opts).loadCache(); err != nil || cached.Status.TotalBytes != 1000 {
		t.Errorf("cache after a failed scan = %+v, %v, want the previous result", cached, err)
	}

	if err := os.Rename(root+"-unmounted", root); err != nil {
		t.Fatal(err)
	}

	s.runScan(context.Background())

	if got := s.Status(); got.Error != "" {
		t.Errorf("error after a good scan = %q", got.Error)
	}
}

func TestFailedFirstScanHasNoData(t *testing.T) {
	s := New(Options{ID: "disk", Root: filepath.Join(t.TempDir(), "missing")})
	s.runScan(context.Background())

	if got := s.Status(); got.HasData || got.Error == "" {
		t.Errorf("status = %+v, want an error and no data", got)
	}
}

// The scan hour is kept over a clock change, when a day is not 24 hours.
func TestNextScanAcrossClockChange(t *testing.T) {
	london, err := time.LoadLocation("Europe/London")
	if err != nil {
		t.Fatal(err)
	}

	for name, now := range map[string]time.Time{
		"spring": time.Date(2026, 3, 28, 4, 0, 0, 0, london),
		"autumn": time.Date(2026, 10, 24, 4, 0, 0, 0, london),
	} {
		next := nextScan(now, 3)
		if next.Hour() != 3 || next.Day() != now.Day()+1 {
			t.Errorf("%s: next scan = %v, want 03:00 the next day", name, next)
		}
	}
}
