# Find references from the code editor

Ada Studio displays reference counts above functions, methods, variables and
properties in AdaScript and Swift files in the desktop workbench. A count covers
source occurrences that the language service can resolve in the current project.
For variables the count includes reads and writes.

Select a positive count to open the references menu. It groups locations by
project-relative file path and shows each location's line, column and nearby
source. Select a row to open the file and reveal the occurrence. From the
keyboard, focus the count, press Enter, choose a row with Up or Down, and press
Enter to jump. Escape closes the menu.

## AdaScript example

    func reward() {
        return 2;
    }

    func collect() {
        var coins = reward();
        System.print(coins);
    }

The two counts above reward and coins each show one reference. The reference
on reward opens the initializer of coins. AdaScript counts current open
buffers, including unsaved edits.

## Swift example

    func reward() -> Int {
        2
    }

    func collect() {
        let coins = reward()
        print(coins)
    }

In an indexed SwiftPM workspace, selecting the count above reward opens the
call in collect. The local count for coins uses the active Swift buffer.
Project-wide Swift counts require a current SourceKit-LSP index. If a
cross-file count has not reappeared after a source edit, build the package
to refresh its index.

A zero count means the analysis found zero resolved uses. Dynamic calls and
engine callbacks may still use the declaration. During analysis or when a
current index is unavailable, the editor withholds the count.
