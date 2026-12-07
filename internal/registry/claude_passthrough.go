package registry

import "strings"

// IsUnregisteredClaudeModel reports whether model looks like an Anthropic
// model ID ("claude-...") that no provider has registered.
//
// Fork addition (AC40/CLIProxyAPI, branch bp-deploy): such models are routed
// to Claude OAuth credentials as-is, so a new Claude model works before the
// remote model catalog lists it. Anthropic itself rejects unknown IDs.
func IsUnregisteredClaudeModel(model string) bool {
	m := strings.ToLower(strings.TrimSpace(model))
	if !strings.HasPrefix(m, "claude-") {
		return false
	}
	return len(GetGlobalRegistry().GetModelProviders(m)) == 0
}
