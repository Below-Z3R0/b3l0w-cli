package ytmusiccli

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic"
)

// runFeed implementa `home`, `charts` y `search`: las tres pantallas que
// devuelven un feed de canciones.
func (app *app) runFeed(args []string, kind string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	limit := f.number("limit", 24)
	thumbsDir := f.value("thumbs", "")

	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	client := ytmusic.NewClient()

	var feed ytmusic.Feed
	var err error
	switch kind {
	case "home":
		feed, err = ytmusic.Home(ctx, client, f.value("continuation", ""))
	case "charts":
		feed, err = ytmusic.Charts(ctx, client, f.value("country", ""))
	case "search":
		query := f.value("query", "")
		if query == "" && len(f.pos) > 0 {
			query = strings.Join(f.pos, " ")
		}
		feed, err = ytmusic.Search(ctx, client, query, f.value("continuation", ""))
	}
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	feed.Items = ytmusic.EnrichDurations(ctx, client, feed.Items, limit)
	if thumbsDir != "" {
		feed.Items = ytmusic.Thumbs(ctx, thumbsDir, feed.Items, limit)
	}
	return app.emit(feed, f.bools["json"], func() {
		fmt.Fprintf(app.out, "%s · %s · %d canciones\n", feed.Source, feed.Title, len(feed.Items))
		for index, song := range feed.Items {
			if index >= 10 {
				break
			}
			fmt.Fprintf(app.out, "  %-52.52s %-24.24s %s\n", song.Title, song.Artist, song.Duration)
		}
	})
}
