//go:build withshell

package shellembed

import "embed"

// dist is populated from the repo's quickshell/ tree by `make shell-embed`
// before any tagged build; it is never committed.
//
//go:embed all:dist
var distFS embed.FS
