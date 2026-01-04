import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    property int usedPercent: 0
    property string usedSize: "0G"
    property string totalSize: "0G"
    property string freeSize: "0G"
    property var treeData: []
    property bool isLoading: false
    property string deleteTarget: ""
    property bool showDeleteConfirm: false
    property var expandedPaths: ({})
    property var childrenCache: ({})
    property string loadingPath: ""

    popoutWidth: 480
    popoutHeight: 550

    Component.onCompleted: {
        updateDiskUsage()
        diskTimer.start()
    }

    Timer {
        id: diskTimer
        interval: 30000
        repeat: true
        running: true
        onTriggered: updateDiskUsage()
    }

    function updateDiskUsage() {
        diskProcess.running = true
    }

    function loadRootDirs() {
        isLoading = true
        rootDirsProcess.running = true
    }

    function toggleExpand(path) {
        if (expandedPaths[path]) {
            // Collapse
            var newExpanded = Object.assign({}, expandedPaths)
            delete newExpanded[path]
            expandedPaths = newExpanded
            rebuildTree()
        } else {
            // Expand - load children if not cached
            if (childrenCache[path]) {
                var newExpanded = Object.assign({}, expandedPaths)
                newExpanded[path] = true
                expandedPaths = newExpanded
                rebuildTree()
            } else {
                loadingPath = path
                childLoadProcess.command = ["sh", "-c", "({ du -h --max-depth=1 '" + path + "' 2>/dev/null | sed 's/$/\\td/'; find '" + path + "' -maxdepth 1 -type f -exec sh -c 'du -h \"$1\" | sed \"s/$/\\tf/\"' _ {} \\; 2>/dev/null; } | sort -hr | head -30)"]
                childLoadProcess.running = true
            }
        }
    }

    function rebuildTree() {
        var result = []
        var rootItems = childrenCache["/"] || []

        for (var i = 0; i < rootItems.length; i++) {
            addItemToTree(result, rootItems[i], 0)
        }

        treeData = result
    }

    function addItemToTree(result, item, depth) {
        var isFile = item.isFile || false
        result.push({
            size: item.size,
            path: item.path,
            depth: depth,
            expanded: expandedPaths[item.path] || false,
            isFile: isFile,
            hasChildren: !isFile
        })

        if (!isFile && expandedPaths[item.path] && childrenCache[item.path]) {
            var children = childrenCache[item.path]
            for (var i = 0; i < children.length; i++) {
                addItemToTree(result, children[i], depth + 1)
            }
        }
    }

    function deleteFolder(path) {
        deleteTarget = path
        showDeleteConfirm = true
    }

    property string deleteCmd: ""

    function confirmDelete() {
        if (deleteTarget !== "") {
            deleteCmd = deleteTarget
            console.log("Deleting: " + deleteCmd)
            deleteProcess.running = true
        }
        showDeleteConfirm = false
        deleteTarget = ""
    }

    function cancelDelete() {
        showDeleteConfirm = false
        deleteTarget = ""
    }

    function canDelete(path, isFile) {
        // Never delete root
        if (path === "/") return false
        // Never delete /proc, /sys, /dev contents
        if (path.indexOf("/proc") === 0 || path.indexOf("/sys") === 0 || path.indexOf("/dev") === 0) return false
        // Protect top-level system directories (but allow deleting stuff inside them)
        var systemDirs = ["/bin", "/boot", "/etc", "/home", "/lib", "/lib64", "/opt", "/root", "/run", "/sbin", "/srv", "/tmp", "/usr", "/var"]
        if (systemDirs.indexOf(path) !== -1) return false
        return true
    }

    function getUsageColor() {
        if (usedPercent >= 90) return Theme.error
        if (usedPercent >= 75) return Theme.warning
        return Theme.success
    }

    Process {
        id: diskProcess
        command: ["sh", "-c", "df -h / | awk 'NR==2 {print $3, $2, $4, $5}' | sed 's/%//'"]
        running: false

        stdout: SplitParser {
            onRead: data => {
                var parts = data.trim().split(" ")
                if (parts.length >= 4) {
                    root.usedSize = parts[0]
                    root.totalSize = parts[1]
                    root.freeSize = parts[2]
                    root.usedPercent = parseInt(parts[3]) || 0
                }
            }
        }
    }

    Process {
        id: rootDirsProcess
        command: ["sh", "-c", "({ du -h --max-depth=1 / 2>/dev/null | sed 's/$/\\td/'; find / -maxdepth 1 -type f -exec sh -c 'du -h \"$1\" | sed \"s/$/\\tf/\"' _ {} \\; 2>/dev/null; } | sort -hr | head -30)"]
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                var lines = data.trim().split("\n")
                var dirs = []
                for (var i = 0; i < lines.length; i++) {
                    var parts = lines[i].split("\t")
                    if (parts.length >= 2 && parts[1] !== "/") {
                        dirs.push({
                            size: parts[0],
                            path: parts[1],
                            isFile: parts[2] === "f"
                        })
                    }
                }
                var newCache = Object.assign({}, root.childrenCache)
                newCache["/"] = dirs
                root.childrenCache = newCache
                root.isLoading = false
                root.rebuildTree()
            }
        }

        onExited: (exitCode, exitStatus) => {
            root.isLoading = false
        }
    }

    Process {
        id: childLoadProcess
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                var lines = data.trim().split("\n")
                var dirs = []
                var parentPath = root.loadingPath
                for (var i = 0; i < lines.length; i++) {
                    var parts = lines[i].split("\t")
                    if (parts.length >= 2 && parts[1] !== parentPath) {
                        dirs.push({
                            size: parts[0],
                            path: parts[1],
                            isFile: parts[2] === "f"
                        })
                    }
                }
                var newCache = Object.assign({}, root.childrenCache)
                newCache[parentPath] = dirs
                root.childrenCache = newCache

                var newExpanded = Object.assign({}, root.expandedPaths)
                newExpanded[parentPath] = true
                root.expandedPaths = newExpanded

                root.loadingPath = ""
                root.rebuildTree()
            }
        }

        onExited: (exitCode, exitStatus) => {
            root.loadingPath = ""
        }
    }

    Process {
        id: deleteProcess
        command: ["rm", "-rf", root.deleteCmd]
        running: false

        onRunningChanged: {
            if (running) {
                console.log("Delete process started for: " + root.deleteCmd)
            }
        }

        onExited: (exitCode, exitStatus) => {
            console.log("Delete process exited with code: " + exitCode)
            // Clear cache and reload
            root.deleteCmd = ""
            root.childrenCache = {}
            root.expandedPaths = {}
            root.loadRootDirs()
            root.updateDiskUsage()
        }
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS

            DankIcon {
                name: "hard_drive"
                size: Theme.iconSize - 6
                color: root.getUsageColor()
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: root.usedPercent + "%"
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: root.getUsageColor()
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS

            DankIcon {
                name: "hard_drive"
                size: Theme.iconSize - 6
                color: root.getUsageColor()
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                text: root.usedPercent + "%"
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: root.getUsageColor()
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    popoutContent: Component {
        PopoutComponent {
            id: popout
            headerText: "Disk Usage"
            detailsText: root.usedSize + " / " + root.totalSize + " (" + root.freeSize + " free)"
            showCloseButton: true

            Component.onCompleted: {
                root.loadRootDirs()
            }

            Column {
                width: parent.width
                spacing: Theme.spacingM

                // Usage bar
                Rectangle {
                    width: parent.width
                    height: 60
                    radius: Theme.cornerRadius
                    color: Theme.surfaceVariant

                    Column {
                        anchors.fill: parent
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingS

                        Item {
                            width: parent.width
                            height: 16

                            StyledText {
                                text: "Root filesystem (/)"
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            StyledText {
                                text: root.usedSize + " / " + root.totalSize
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 20
                            radius: 10
                            color: Theme.surfaceContainerHigh

                            Rectangle {
                                width: parent.width * (root.usedPercent / 100)
                                height: parent.height
                                radius: 10
                                color: root.getUsageColor()

                                Behavior on width {
                                    NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                                }
                            }

                            StyledText {
                                anchors.centerIn: parent
                                text: root.usedPercent + "%"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: Theme.surfaceText
                            }
                        }
                    }
                }

                // Header with refresh
                Rectangle {
                    width: parent.width
                    height: 36
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainerHigh

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.spacingS
                        anchors.rightMargin: Theme.spacingS

                        StyledText {
                            text: "Directory Tree"
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Bold
                            color: Theme.primary
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Rectangle {
                            width: 70
                            height: 26
                            radius: 13
                            color: Theme.surfaceVariant
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter

                            Row {
                                anchors.centerIn: parent
                                spacing: 4

                                DankIcon {
                                    name: "refresh"
                                    size: 14
                                    color: Theme.surfaceText
                                    anchors.verticalCenter: parent.verticalCenter

                                    RotationAnimation on rotation {
                                        running: root.isLoading
                                        from: 0
                                        to: 360
                                        duration: 1000
                                        loops: Animation.Infinite
                                    }
                                }

                                StyledText {
                                    text: "Scan"
                                    font.pixelSize: 11
                                    color: Theme.surfaceText
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: !root.isLoading
                                onClicked: {
                                    root.childrenCache = {}
                                    root.expandedPaths = {}
                                    root.loadRootDirs()
                                }
                            }
                        }
                    }
                }

                // Delete confirmation
                Rectangle {
                    width: parent.width
                    height: root.showDeleteConfirm ? 70 : 0
                    radius: Theme.cornerRadius
                    color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.2)
                    visible: root.showDeleteConfirm
                    clip: true

                    Behavior on height {
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }

                    Column {
                        anchors.fill: parent
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingXS

                        StyledText {
                            text: "Delete " + root.deleteTarget + "?"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.error
                            elide: Text.ElideMiddle
                            width: parent.width
                        }

                        Row {
                            spacing: Theme.spacingS

                            Rectangle {
                                width: 80
                                height: 28
                                radius: 6
                                color: Theme.error

                                StyledText {
                                    anchors.centerIn: parent
                                    text: "Delete"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: Theme.onError
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.confirmDelete()
                                }
                            }

                            Rectangle {
                                width: 80
                                height: 28
                                radius: 6
                                color: Theme.surfaceVariant

                                StyledText {
                                    anchors.centerIn: parent
                                    text: "Cancel"
                                    font.pixelSize: 11
                                    color: Theme.surfaceText
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.cancelDelete()
                                }
                            }
                        }
                    }
                }

                // Tree list
                Rectangle {
                    width: parent.width
                    height: root.showDeleteConfirm ? 280 : 360
                    radius: Theme.cornerRadius
                    color: Theme.surfaceVariant

                    Behavior on height {
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }

                    // Loading state
                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.spacingS
                        visible: root.isLoading && root.treeData.length === 0

                        DankIcon {
                            name: "hourglass_empty"
                            size: 32
                            color: Theme.surfaceVariantText
                            anchors.horizontalCenter: parent.horizontalCenter

                            RotationAnimation on rotation {
                                running: root.isLoading
                                from: 0
                                to: 360
                                duration: 2000
                                loops: Animation.Infinite
                            }
                        }

                        StyledText {
                            text: "Scanning directories..."
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    }

                    // Tree list
                    ListView {
                        id: treeList
                        anchors.fill: parent
                        anchors.margins: Theme.spacingXS
                        model: root.treeData
                        clip: true
                        spacing: 1
                        visible: root.treeData.length > 0

                        delegate: Rectangle {
                            width: treeList.width
                            height: 30
                            radius: 4
                            color: rowMouseArea.containsMouse ? Qt.rgba(255, 255, 255, 0.05) : "transparent"

                            // Background mouse area for row click (folders only)
                            MouseArea {
                                id: rowMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: modelData.isFile ? Qt.ArrowCursor : Qt.PointingHandCursor
                                onClicked: {
                                    if (!modelData.isFile) {
                                        root.toggleExpand(modelData.path)
                                    }
                                }
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 8 + (modelData.depth * 20)
                                anchors.rightMargin: 8
                                spacing: 6

                                // Expand/collapse icon (only for folders)
                                Rectangle {
                                    width: 20
                                    height: 20
                                    radius: 4
                                    color: "transparent"
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !modelData.isFile

                                    DankIcon {
                                        name: root.loadingPath === modelData.path ? "hourglass_empty" : (modelData.expanded ? "expand_more" : "chevron_right")
                                        size: 16
                                        color: Theme.surfaceVariantText
                                        anchors.centerIn: parent

                                        RotationAnimation on rotation {
                                            running: root.loadingPath === modelData.path
                                            from: 0
                                            to: 360
                                            duration: 1000
                                            loops: Animation.Infinite
                                        }
                                    }
                                }

                                // Spacer for files (to align with folders)
                                Item {
                                    width: 20
                                    height: 20
                                    visible: modelData.isFile
                                }

                                // Folder/File icon
                                DankIcon {
                                    name: modelData.isFile ? "description" : (modelData.expanded ? "folder_open" : "folder")
                                    size: 16
                                    color: modelData.isFile ? Theme.surfaceVariantText : Theme.primary
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                // Size badge
                                Rectangle {
                                    width: 50
                                    height: 20
                                    radius: 4
                                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.2)
                                    anchors.verticalCenter: parent.verticalCenter

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData.size
                                        font.pixelSize: 9
                                        font.weight: Font.Medium
                                        font.family: "MapleMono NF CN"
                                        color: Theme.surfaceText
                                    }
                                }

                                // Path name (only last part)
                                StyledText {
                                    text: {
                                        var p = modelData.path
                                        var parts = p.split("/")
                                        return parts[parts.length - 1] || p
                                    }
                                    font.pixelSize: 11
                                    color: Theme.surfaceText
                                    elide: Text.ElideRight
                                    width: parent.width - 170 - (modelData.depth * 20)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                // Delete button
                                Rectangle {
                                    width: 24
                                    height: 24
                                    radius: 4
                                    color: deleteMouseArea.containsMouse ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.3) : "transparent"
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: root.canDelete(modelData.path, modelData.isFile)
                                    z: 10

                                    DankIcon {
                                        name: "delete"
                                        size: 14
                                        color: deleteMouseArea.containsMouse ? Theme.error : Theme.surfaceVariantText
                                        anchors.centerIn: parent
                                    }

                                    MouseArea {
                                        id: deleteMouseArea
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        hoverEnabled: true
                                        propagateComposedEvents: false
                                        onClicked: {
                                            root.deleteFolder(modelData.path)
                                            mouse.accepted = true
                                        }
                                    }
                                }
                            }
                        }

                        ScrollBar.vertical: ScrollBar {
                            active: true
                        }
                    }
                }
            }
        }
    }
}
