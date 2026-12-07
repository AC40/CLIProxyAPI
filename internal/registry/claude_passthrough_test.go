package registry

import "testing"

func TestIsUnregisteredClaudeModel(t *testing.T) {
	cases := map[string]bool{
		"claude-opus-99-0":        true,
		"Claude-Sonnet-99-0":      true,
		"gpt-5":                   false,
		"":                        false,
		"anthropic/claude-opus-5": false,
	}
	for model, want := range cases {
		if got := IsUnregisteredClaudeModel(model); got != want {
			t.Errorf("IsUnregisteredClaudeModel(%q) = %v, want %v", model, got, want)
		}
	}
}
