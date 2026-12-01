.pragma library
// The twelve system text-size steps (seven standard, five accessibility) and the Body size and
// leading at each, used by the Text Size preview. `display.textSize` stores the step index.
// Kept here until the Kit exposes the table (docs/core-requests/kit-settings.md).

var count = 12
var defaultStep = 3            // "Large"
var standardMax = 6            // last step without the accessibility sizes
var names = ["Extra Small", "Small", "Medium", "Default", "Large", "Extra Large", "Extra Extra Large",
             "Accessibility 1", "Accessibility 2", "Accessibility 3", "Accessibility 4", "Accessibility 5"]
var body = [14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53]
var bodyLeading = [19, 20, 21, 22, 24, 26, 29, 34, 40, 48, 56, 62]
