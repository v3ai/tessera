// Shared state of SwipeActions rows: only one row is open at a time.
.pragma library

var openRow = null

function setOpen(row) {
    if (openRow && openRow !== row) {
        try {
            openRow.close()
        } catch (e) {
            // the row was destroyed meanwhile
        }
    }
    openRow = row
}

function clear(row) {
    if (openRow === row)
        openRow = null
}
