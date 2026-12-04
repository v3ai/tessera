// AppCategories — the App Library's category table, public so other modules name things
// the same way (the home screen names a new folder after its apps' shared category).
//
//   AppCategories.categoryOf(["Telephony"]) -> "social"
//   AppCategories.title("social")           -> "Social"
//   AppCategories.folderName(appA, appB)    -> shared category title, else B's, else "Folder"
pragma Singleton
import QtQuick
import Tessera.Core
import "Library.js" as Lib

QtObject {
    function categoryOf(categories: var): var { return Lib.categoryOf(categories) }
    function title(id: var): var { return Lib.categoryTitle(id) }
    // Default name of a folder made from two apps (freedesktop categories of each).
    function folderName(categoriesA: var, categoriesB: var): var {
        const a = Lib.categoryOf(categoriesA), b = Lib.categoryOf(categoriesB)
        if (a === b && a !== Lib.otherCategory())
            return title(a)
        if (b !== Lib.otherCategory())
            return title(b)
        return qsTr("Folder")
    }
}
