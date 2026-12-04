package ipc

import "testing"

func TestAccentHex(t *testing.T) {
	cases := []struct {
		name  string
		value any
		want  string
	}{
		{"rgb struct", []any{1.0, 0.5, 0.0}, "#FF8000"},
		{"black", []any{0.0, 0.0, 0.0}, "#000000"},
		{"white", []any{1.0, 1.0, 1.0}, "#FFFFFF"},
		{"gnome blue", []any{0.20784313725490197, 0.5176470588235295, 0.8941176470588236}, "#3584E4"},
		{"rounding", []any{0.5, 0.5, 0.5}, "#808080"},
		{"no preference zero", uint32(0), ""},
		{"wrong length", []any{0.1, 0.2}, ""},
		{"not a slice", "red", ""},
		{"nil", nil, ""},
		{"out of range", []any{1.5, 0.0, 0.0}, ""},
		{"negative", []any{-0.1, 0.0, 0.0}, ""},
		{"non-double member", []any{"1", 0.0, 0.0}, ""},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := accentHex(c.value); got != c.want {
				t.Errorf("accentHex(%v) = %q, want %q", c.value, got, c.want)
			}
		})
	}
}
