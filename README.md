# TreeSize DMS Plugin

Disk usage analyzer plugin for [Dunk Material Shell](https://github.com/nicholashanson/dms).

## Features

- Shows disk usage percentage in the panel bar
- Click to open detailed view with directory tree
- Interactive tree navigation - click folders to expand
- Size visualization for directories and files
- Delete functionality with confirmation dialog
- Auto-refresh every 30 seconds
- Color-coded usage indicator (green/yellow/red)

## Installation

1. Copy the plugin folder to your DMS plugins directory:
```bash
cp -r treesize-dms ~/.config/DankMaterialShell/plugins/diskUsage
```

2. Enable the plugin in DMS settings

## Files

- `plugin.json` - Plugin manifest
- `DiskUsageWidget.qml` - Main widget component

## Screenshot

The widget displays:
- Disk usage bar with percentage
- Directory tree sorted by size
- Expand/collapse folders
- Delete button for removable items

## License

MIT
