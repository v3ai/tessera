import QtQuick
import Tessera.Kit

// Details of one item.
Sheet {
    id: sheet
    objectName: "infoSheet"
    title: "Info"
    property var info: ({})

    function show(path) {
        info = FilesBackend.fileInfo(path)
        present("medium")
    }

    trailing: NavButton { text: "Done"; bold: true; objectName: "infoDone"; onClicked: sheet.dismiss() }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        ListSection {
            ListRow {
                objectName: "infoName"
                title: "Name"
                value: sheet.info.name !== undefined ? sheet.info.name : ""
                selectable: false
            }
            ListRow { objectName: "infoKind"; title: "Kind"; value: sheet.info.kindLabel !== undefined ? sheet.info.kindLabel : ""; selectable: false }
            ListRow {
                objectName: "infoSize"
                title: sheet.info.isDir ? "Size on disk" : "Size"
                value: sheet.info.sizeText !== undefined ? sheet.info.sizeText : ""
                selectable: false
            }
            ListRow {
                visible: sheet.info.isDir === true
                title: "Items"
                value: sheet.info.items !== undefined ? String(sheet.info.items) : ""
                selectable: false
            }
        }
        ListSection {
            ListRow { objectName: "infoWhere"; title: "Where"; value: sheet.info.where !== undefined ? FilesBackend.displayPath(sheet.info.where) : ""; selectable: false }
            ListRow { title: "Modified"; value: sheet.info.modifiedText !== undefined ? sheet.info.modifiedText : ""; selectable: false }
            ListRow { title: "Created"; value: sheet.info.createdText !== undefined ? sheet.info.createdText : ""; selectable: false }
        }
        ListSection {
            ListRow {
                title: "Permissions"
                value: sheet.info.writable ? "Read and write" : (sheet.info.readable ? "Read only" : "No access")
                selectable: false
            }
        }
    }
}
