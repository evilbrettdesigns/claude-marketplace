# claude-marketplace

Open source Claude Code plugins from gtibrett, released under the MIT License.

## Install

```bash
/plugin marketplace add gtibrett/claude-marketplace
/plugin install fontawesome@gtibrett
```

Or add it to a project's `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "gtibrett": {
      "source": {
        "source": "github",
        "repo": "gtibrett/claude-marketplace"
      }
    }
  }
}
```

## Plugins

| Plugin | Description |
|--------|-------------|
| [**fontawesome**](plugins/fontawesome) | FontAwesome toolkit for React: live icon search, install (Free/Pro Kit/Pro npm), styling, stack/mask/layer compositing, tree-shake subsetting and best-practice audits. |

## Adding a plugin

Each plugin lives in `plugins/<name>/` with a `.claude-plugin/plugin.json` manifest and at least one skill or command. Add an entry for it to `.claude-plugin/marketplace.json`.
