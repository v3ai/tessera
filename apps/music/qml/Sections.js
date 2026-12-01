.pragma library
// GroupedListView sections need roles; library lists are plain arrays, so mirror just the section
// key of each entry into a ListModel (the delegate reads the full entry from the array by index).
function fill(listModel, entries) {
    listModel.clear()
    for (var i = 0; i < entries.length; ++i)
        listModel.append({ "initial": entries[i].initial })
}

function plural(n, one, many) {
    return n + " " + (n === 1 ? one : many)
}
