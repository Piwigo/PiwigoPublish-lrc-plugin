# PiwigoPublish LRC Plugin (Piwigo Server Plugin)

This is the server-side companion plugin for the PiwigoPublish Lightroom plugin.
It adds webservice methods for album sort order and video support diagnostics/configuration.

## What It Adds

This plugin registers:

- `pwg.piwigopublish.categories.setSortOrder`
- `pwg.piwigopublish.video.getConfig`
- `pwg.piwigopublish.video.enableSupport`

The methods are restricted to webmaster access
The video methods power the plugin admin page.

The method `pwg.piwigopublish.categories.setSortOrder` updates `piwigo_categories.image_order` for the target album.

- `pwg.piwigopublish.video.getConfig` returns environment diagnostics and video readiness.
- `pwg.piwigopublish.video.enableSupport` safely enables video uploads in `local/config/config.inc.php`.

Supported values:

- `random`
- `<field> ASC|DESC`

Supported fields:

- `rank`
- `id`
- `file`
- `name`
- `date_available`
- `date_creation`
- `hit`
- `average_rate`

Examples:

- `rank ASC`
- `date_available DESC`
- `random`

## Quick Install (Recommended)

1. In Piwigo Admin:

- Go to Plugins.
- Use Add a new plugin.
- Search for piwigoPublish-lrc-plugin`
- Click Add
- Activate PiwigoPublish LRC Plugin.

## Manual Install (Alternative)

1. Copy this folder into your Piwigo plugins directory.
2. Folder name should remain `piwigoPublish-lrc-plugin`.
3. In Piwigo Admin, go to Plugins and activate PiwigoPublish LRC Plugin.

## API Usage Example

Use a Piwigo API key belonging to a webmaster account and permitted to call
these methods. These examples require Piwigo 16.5 or later; Piwigo supplies
the security token internally for API-key requests.

Call the preferred namespaced method.

```bash
curl -s -X POST "https://your-piwigo/ws.php?format=json" \
  -H "X-PIWIGO-API: YOUR_API_KEY" \
  -d "method=pwg.piwigopublish.categories.setSortOrder" \
  -d "category_id=123" \
  -d "image_order=rank ASC" \
  -d "format=json"
```

If accepted, response includes `result.image_order`.
If invalid, response is `stat=fail` with an `Invalid image_order value` message.

Enable video support (webmaster only):

```bash
curl -s -X POST "https://your-piwigo/ws.php?format=json" \
  -H "X-PIWIGO-API: YOUR_API_KEY" \
  -d "method=pwg.piwigopublish.video.enableSupport" \
  -d "format=json"
```

Get video/server diagnostics (webmaster only):

```bash
curl -s -G "https://your-piwigo/ws.php?format=json" \
  -H "X-PIWIGO-API: YOUR_API_KEY" \
  -d "method=pwg.piwigopublish.video.getConfig" \
  -d "format=json"
```

## Admin Page

The plugin includes a webmaster-only admin page named `PiwigoPublish LRC Companion` with:

- Video readiness status
- One-click video upload support enablement
- VideoJS plugin detection
- Server diagnostics (FFmpeg, FFprobe, ExifTool, MediaInfo, PHP/runtime info)

## Migration Note

If you were testing the previous standalone video companion, update WS method names as follows:

- `pwg.companion.getConfig` -> `pwg.piwigopublish.video.getConfig`
- `pwg.companion.enableVideoSupport` -> `pwg.piwigopublish.video.enableSupport`

The old `pwg.companion.*` method names are not provided in this merged plugin.

## Notes on Method Naming

The namespaced method avoids potential future naming conflicts with Piwigo core methods.
